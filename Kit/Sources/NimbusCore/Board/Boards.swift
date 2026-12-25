import Foundation

// Lo que enseña cada pantalla, ya decidido y ya escrito. Las vistas no calculan ni redactan nada.

/// Los colores de las asignaturas. `pink` es solo para quien espera respuesta; `veil`, para lo que aún no ha empezado.
public enum Tone: String, Codable, Sendable, CaseIterable { case orange, yellow, mint, cream, pink, paper, veil }

/// En qué está el envío de una respuesta. Los segundos los lleva `ReplyOutbox`, para no rehacer las pantallas 60 veces por segundo.
public enum SendingState: Sendable, Hashable {
    case idle
    /// Aún se puede deshacer: no ha salido nada.
    case holding(mailID: String)
    /// Ya está en manos de Gmail: no se puede deshacer.
    case sending(mailID: String)
    case sent(mailID: String)
    /// Seguro que no ha salido.
    case failed(mailID: String, reason: String)
    /// Se cortó a medias y no se sabe si salió. Nunca se repite solo.
    case unsure(mailID: String)
    case needsPermission(mailID: String)
    public var mailID: String? {
        switch self {
        case .idle: nil
        case .holding(let id), .sending(let id), .sent(let id), .failed(let id, _), .unsure(let id), .needsPermission(let id): id
        }
    }
}

public struct BoardInput: Sendable {
    public var snapshot: Snapshot
    public var plan: DayPlan
    public var settings: AppSettings
    public var work: WorkBook
    /// La propuesta de «Planificar», aún sin reservar. Nil si no hay ninguna a la vista.
    public var proposal: WeekPlan?
    public var sending: SendingState
    /// Por el id del evento: «Llueve al salir».
    public var weatherNotes: [String: String]
    public var now: Date
    public var calendar: Calendar
    public init(snapshot: Snapshot, plan: DayPlan, settings: AppSettings, work: WorkBook = WorkBook(), proposal: WeekPlan? = nil, sending: SendingState = .idle,
                weatherNotes: [String: String] = [:], now: Date, calendar: Calendar) {
        self.snapshot = snapshot; self.plan = plan; self.settings = settings; self.work = work; self.proposal = proposal; self.sending = sending
        self.weatherNotes = weatherNotes; self.now = now; self.calendar = calendar
    }
}

// MARK: Hoy

public struct TodayBoard: Sendable, Hashable {
    public var next: NextCard?
    public var task: TaskCard?
    public var waiting: WaitingCard?
    /// Cuántas cosas más esperan detrás de `waiting`.
    public var moreWaiting: Int
    /// Cuando no hay ni tarea ni nadie esperando: «No queda nada pendiente.», o que no se ha podido leer algo.
    public var empty: String?
    // Lo de aquí abajo solo lo enseña la talla vertical del iPad.
    /// Lo que queda hoy después de `next`. Nil si no hay nada más.
    public var later: LaterCard?
    /// Todos los que esperan, en su orden. El primero es `waiting`.
    public var allWaiting: [WaitingCard]
    /// Los choques de hoy que aún no han pasado.
    public var clashes: [TodayClash]
    /// Lo primero de mañana con hora.
    public var tomorrow: TomorrowCard?
    public init(next: NextCard? = nil, task: TaskCard? = nil, waiting: WaitingCard? = nil, moreWaiting: Int = 0, empty: String? = nil,
                later: LaterCard? = nil, allWaiting: [WaitingCard]? = nil, clashes: [TodayClash] = [], tomorrow: TomorrowCard? = nil) {
        self.next = next; self.task = task; self.waiting = waiting; self.moreWaiting = moreWaiting; self.empty = empty
        self.later = later; self.allWaiting = allWaiting ?? waiting.map { [$0] } ?? []; self.clashes = clashes; self.tomorrow = tomorrow
    }
}

/// Lo siguiente con hora. Hoy, la hora es enorme.
public struct NextCard: Sendable, Hashable {
    public var id: String
    /// «15:30».
    public var clock: String
    public var title: String
    /// Uno o dos renglones cortos: «Aula 12, en 2 h 25 min», «Llueve al salir.».
    public var lines: [String]
    public var url: URL?
    /// Ya ha empezado: la hora grande es la de acabar.
    public var isNow: Bool
    /// El color de su clase.
    public var tone: Tone
    /// Cuándo empieza y acaba.
    public var start: Date?
    public var end: Date?
    /// «En 20 min», «Acaba en 40 min», «Mañana», «El viernes».
    public var countdown: String
    /// El sitio a secas, y lo que dice el tiempo. Vacíos si no hay.
    public var place: String
    public var note: String
    /// «Choca con Álgebra lineal.».
    public var clashLine: String?
    public init(id: String, clock: String, title: String, lines: [String], url: URL? = nil, isNow: Bool = false, tone: Tone = .cream,
                start: Date? = nil, end: Date? = nil, countdown: String = "", place: String = "", note: String = "", clashLine: String? = nil) {
        self.id = id; self.clock = clock; self.title = title; self.lines = lines; self.url = url; self.isNow = isNow
        self.tone = tone; self.start = start; self.end = end; self.countdown = countdown; self.place = place; self.note = note; self.clashLine = clashLine
    }
    /// Los renglones de la talla vertical: el choque manda sobre el tiempo.
    public var tallLines: [String] { clashLine.map { Array(lines.prefix(1)) + [$0] } ?? lines }
    /// Los de «te toca ya», donde la cuenta atrás va aparte y en grande.
    public var dueLines: [String] { [place, clashLine ?? note].filter { !$0.isEmpty } }
}

/// Lo que toca hacer: una entrega o una lección.
public struct TaskCard: Sendable, Hashable, Identifiable {
    /// El id de la tarea de Classroom, o `course:<uuid>`.
    public var id: String
    public var title: String
    public var tone: Tone
    /// «Para hoy a las 23:59.», «Cabe antes de Física.».
    public var lines: [String]
    /// Lo que calcula la persona. Nil: no se sabe, y no se inventa.
    public var minutes: Int?
    public var isRunning: Bool
    /// Al empezar la sesión, y a esta hora se acaba. Solo si está en marcha.
    public var endsAt: Date?
    /// Con lo que arrancaría «Empezar», en segundos.
    public var startSeconds: Int
    public var url: URL?
    public init(id: String, title: String, tone: Tone, lines: [String], minutes: Int? = nil, isRunning: Bool = false, endsAt: Date? = nil, startSeconds: Int = 45 * 60, url: URL? = nil) {
        self.id = id; self.title = title; self.tone = tone; self.lines = lines; self.minutes = minutes; self.isRunning = isRunning; self.endsAt = endsAt; self.startSeconds = startSeconds; self.url = url
    }
}

/// Quien espera respuesta. Siempre rosa.
public struct WaitingCard: Sendable, Hashable, Identifiable {
    public enum Action: Sendable, Hashable {
        /// Abre al personaje con la respuesta.
        case reply(mailID: String)
        /// Una invitación o una entrega: se resuelve en la web de Google.
        case open(URL)
        case undoSend, retrySend
        case givePermission
    }
    public var id: String
    /// Dos renglones como mucho: «¿Tutoría con García el jueves a las 16:00?».
    public var title: String
    public var detail: String
    public var actionTitle: String
    public var action: Action
    /// Si se puede quitar de aquí con «Ya está» (se ha resuelto por fuera).
    public var canDismiss: Bool
    public init(id: String, title: String, detail: String, actionTitle: String, action: Action, canDismiss: Bool = true) {
        self.id = id; self.title = title; self.detail = detail; self.actionTitle = actionTitle; self.action = action; self.canDismiss = canDismiss
    }
}

// MARK: Semana

public struct WeekBoard: Sendable, Hashable {
    /// Siete, de lunes a domingo.
    public var days: [WeekDay]
    /// Lo que dice la barra de abajo. Nil: «Pregúntame algo».
    public var line: String?
    /// Hay tareas sin rato y sitio donde ponerlas.
    public var canPlan: Bool
    public var hasReservations: Bool
    /// Hay una propuesta a la vista, sin reservar.
    public var isProposing: Bool
    /// Los colores de lo que se planificaría, para las cuentas del botón.
    public var planTones: [Tone]
    /// `line` donde solo caben unas 45 letras.
    public var shortLine: String?
    /// Solo en domingo: el lunes, con lo primero que tiene. Nil si no hay nada.
    public var nextMonday: WeekDay?
    public init(days: [WeekDay], line: String? = nil, canPlan: Bool = false, hasReservations: Bool = false, isProposing: Bool = false, planTones: [Tone] = [],
                shortLine: String? = nil, nextMonday: WeekDay? = nil) {
        self.days = days; self.line = line; self.canPlan = canPlan; self.hasReservations = hasReservations; self.isProposing = isProposing; self.planTones = planTones
        self.shortLine = shortLine ?? line; self.nextMonday = nextMonday
    }
}

public struct WeekDay: Sendable, Hashable, Identifiable {
    public var id: Date { date }
    /// A las 0:00.
    public var date: Date
    public var number: Int
    /// «lun» y «lunes».
    public var short: String
    public var long: String
    public var isToday: Bool
    public var isPast: Bool
    public var items: [WeekItem]
    public var dues: [DueMark]
    /// Falso si Calendar no se ha podido leer ese día: vacío no significa libre.
    public var isKnown: Bool
    public init(date: Date, number: Int, short: String, long: String, isToday: Bool = false, isPast: Bool = false, items: [WeekItem] = [], dues: [DueMark] = [], isKnown: Bool = true) {
        self.date = date; self.number = number; self.short = short; self.long = long; self.isToday = isToday; self.isPast = isPast; self.items = items; self.dues = dues; self.isKnown = isKnown
    }
}

public struct WeekItem: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case event, reserved, proposed, asked }
    public var id: String
    public var kind: Kind
    /// Entero, y como cabe en una cápsula: «Laboratorio de Física» y «Laboratorio».
    public var title: String
    public var short: String
    public var tone: Tone
    /// Minutos desde las 0:00 de ese día, recortados al día.
    public var from: Int
    public var to: Int
    public var isAllDay: Bool
    public var isPast: Bool
    public var clashes: Bool
    public var needsAnswer: Bool
    /// Lo que dice el personaje al pulsarla: «Física, hoy de 15:30 a 17:00. Aula 12.».
    public var phrase: String
    /// La reserva o el correo del que sale.
    public var reference: String?
    public var url: URL?
    public init(id: String, kind: Kind = .event, title: String, short: String, tone: Tone, from: Int, to: Int, isAllDay: Bool = false, isPast: Bool = false, clashes: Bool = false,
                needsAnswer: Bool = false, phrase: String, reference: String? = nil, url: URL? = nil) {
        self.id = id; self.kind = kind; self.title = title; self.short = short; self.tone = tone; self.from = from; self.to = to; self.isAllDay = isAllDay; self.isPast = isPast
        self.clashes = clashes; self.needsAnswer = needsAnswer; self.phrase = phrase; self.reference = reference; self.url = url
    }
}

/// Lo que vence ese día: un punto de color al pie.
public struct DueMark: Sendable, Hashable, Identifiable {
    /// El de `TaskCard`.
    public var id: String
    /// «Vence el informe».
    public var short: String
    /// «Informe de laboratorio, para mañana a las 23:59.»
    public var phrase: String
    public var tone: Tone
    public init(id: String, short: String, phrase: String, tone: Tone) { self.id = id; self.short = short; self.phrase = phrase; self.tone = tone }
}

// MARK: Cursos

public struct CourseCard: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var done: Int
    public var total: Int
    public var progress: Double
    public var tone: Tone
    /// «Con tres a la semana llegas al 30 de noviembre.»
    public var phrase: String
    public var isPaused: Bool
    public var isFinished: Bool
    /// Un plan de estudio: se cuentan sesiones, no lecciones.
    public var isPlan: Bool
    /// Lo que toca. Nil si no es un plan o está terminado.
    public var next: PlanNext?
    /// El nombre del plan vivo que ya incluye este curso.
    public var partOf: String?
    public init(id: UUID, name: String, done: Int, total: Int, progress: Double, tone: Tone, phrase: String, isPaused: Bool = false, isFinished: Bool = false,
                isPlan: Bool = false, next: PlanNext? = nil, partOf: String? = nil) {
        self.id = id; self.name = name; self.done = done; self.total = total; self.progress = progress; self.tone = tone; self.phrase = phrase; self.isPaused = isPaused; self.isFinished = isFinished
        self.isPlan = isPlan; self.next = next; self.partOf = partOf
    }
}

// MARK: Planes de estudio

/// El paso que toca de un plan.
public struct PlanNext: Sendable, Hashable {
    /// Su sitio en `Course.steps`, desde 0.
    public var index: Int
    public var phase: String
    public var section: String
    public var title: String
    public var short: String
    public var practice: String
    /// «Sesión 3 de 10», si el paso tiene varias.
    public var session: String?
    public var deliverable: String?
    public init(index: Int, phase: String, section: String, title: String, short: String, practice: String, session: String? = nil, deliverable: String? = nil) {
        self.index = index; self.phase = phase; self.section = section; self.title = title; self.short = short; self.practice = practice
        self.session = session; self.deliverable = deliverable
    }
}

/// El plan entero: fases, secciones y filas.
public struct PlanBoard: Sendable, Hashable {
    public enum State: Sendable, Hashable { case done, partial, now, later }
    public struct Row: Sendable, Hashable, Identifiable {
        /// El índice del paso.
        public var id: Int
        public var title: String
        public var short: String
        public var practice: String
        public var state: State
        public var sessions: Int
        public var done: Int
        /// El número de su primera sesión, desde 0.
        public var first: Int
        /// «25 de noviembre»: cuándo tocaba en el calendario original.
        public var planned: String?
        public var deliverable: String?
        public init(id: Int, title: String, short: String, practice: String, state: State, sessions: Int, done: Int, first: Int, planned: String? = nil, deliverable: String? = nil) {
            self.id = id; self.title = title; self.short = short; self.practice = practice; self.state = state; self.sessions = sessions
            self.done = done; self.first = first; self.planned = planned; self.deliverable = deliverable
        }
    }
    public struct Section: Sendable, Hashable, Identifiable {
        public var id: Int
        public var title: String
        public var rows: [Row]
        public var sessions: Int
        public var done: Int
        public init(id: Int, title: String, rows: [Row], sessions: Int, done: Int) {
            self.id = id; self.title = title; self.rows = rows; self.sessions = sessions; self.done = done
        }
    }
    public struct Phase: Sendable, Hashable, Identifiable {
        public var id: Int
        public var title: String
        public var sections: [Section]
        public init(id: Int, title: String, sections: [Section]) { self.id = id; self.title = title; self.sections = sections }
    }
    public var courseID: UUID
    public var name: String
    public var tone: Tone
    public var phases: [Phase]
    /// La fila que toca. Nil con todo hecho o sin pasos.
    public var now: Int?
    public var done: Int
    public var total: Int
    /// «Esto tocaba el 25 de noviembre. Con seis a la semana llegas al 3 de marzo.»
    public var phrase: String
    public var isPaused: Bool
    public init(courseID: UUID, name: String, tone: Tone, phases: [Phase], now: Int?, done: Int, total: Int, phrase: String, isPaused: Bool = false) {
        self.courseID = courseID; self.name = name; self.tone = tone; self.phases = phases; self.now = now; self.done = done; self.total = total
        self.phrase = phrase; self.isPaused = isPaused
    }
}

// MARK: Asistente

/// Las piedras de «¿Qué necesitas?». Se contestan aquí, sin IA y sin enviar nada.
public struct Suggestion: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable { case now, clash(day: Date), plan, course(UUID), study(UUID) }
    public var kind: Kind
    /// «¿Qué hago con lo del jueves?»
    public var text: String
    public var tone: Tone
    public var id: String { text }
    public init(kind: Kind, text: String, tone: Tone) { self.kind = kind; self.text = text; self.tone = tone }
}

public struct LocalAnswer: Sendable, Hashable {
    public enum Action: Sendable, Hashable { case startTask(String), reply(mailID: String, at: Date?), reservePlan, showWeek(Date), showCourse(UUID), none }
    public struct Button: Sendable, Hashable { public var title: String; public var action: Action
        public init(title: String, action: Action) { self.title = title; self.action = action } }
    /// Una sola frase grande.
    public var text: String
    public var detail: String?
    /// Lo que viene a cuento, en piedras: hora y nombre.
    public var stones: [Stone]
    public var buttons: [Button]
    /// 0…1 si la respuesta es un avance: los ojos hacen de hilo.
    public var progress: Double?
    public init(text: String, detail: String? = nil, stones: [Stone] = [], buttons: [Button] = [], progress: Double? = nil) {
        self.text = text; self.detail = detail; self.stones = stones; self.buttons = buttons; self.progress = progress
    }
}

public struct Stone: Sendable, Hashable, Identifiable {
    public var id: String { top + "|" + bottom }
    /// «17:30» y «proponer».
    public var top: String
    public var bottom: String
    public var tone: Tone
    /// Punteada: aún no es firme.
    public var isLoose: Bool
    public init(top: String, bottom: String, tone: Tone, isLoose: Bool = false) { self.top = top; self.bottom = bottom; self.tone = tone; self.isLoose = isLoose }
}

/// Lo que se le puede contestar a un correo. Los textos son un punto de partida: la persona los cambia antes de enviar.
public struct ReplyDraft: Sendable, Hashable {
    public struct Option: Sendable, Hashable, Identifiable {
        public var id: String { stone.id }
        public var stone: Stone
        public var text: String
        /// La hora de la que habla, para enseñarla en la semana.
        public var at: Date?
        public init(stone: Stone, text: String, at: Date? = nil) { self.stone = stone; self.text = text; self.at = at }
    }
    public var mailID: String
    /// «García», o las direcciones si la respuesta no iría a la de quien escribe.
    public var to: String
    /// La respuesta iría a otra dirección, y a cuál. Hay que enseñarlo antes de enviar.
    public var detour: String?
    /// La dirección de quien escribe, a la que va la respuesta. Nil si va a otra (`detour`) o si `to` ya lo es.
    public var address: String?
    public var subject: String
    /// Lo que ha escrito, si se tiene. Solo en memoria.
    public var said: String?
    /// La primera es la recomendada. Vacío: no se sabe qué contestar y se escribe a mano.
    public var options: [Option]
    /// Con lo que se abre el papel: lo guardado, la primera opción o «Hola, García:».
    public var opening: String
    public init(mailID: String, to: String, subject: String, said: String? = nil, options: [Option] = [], opening: String, detour: String? = nil, address: String? = nil) {
        self.mailID = mailID; self.to = to; self.subject = subject; self.said = said; self.options = options; self.opening = opening; self.detour = detour; self.address = address
    }
}

/// Única entrada a lo que enseña la ventana. Funciones puras: mismos datos y misma hora, mismo resultado.
public protocol BoardMaking: Sendable {
    func today(_ i: BoardInput) -> TodayBoard
    func week(_ i: BoardInput) -> WeekBoard
    func courses(_ i: BoardInput) -> [CourseCard]
    /// El curso del calendario que aún no está apuntado.
    func courseProposal(_ i: BoardInput) -> CourseProposal?
    /// Un rato para cada tarea sin reservar, antes de su plazo y sin pisar nada. No reserva.
    func plan(_ i: BoardInput) -> WeekPlan
    func suggestions(_ i: BoardInput) -> [Suggestion]
    func answer(_ kind: Suggestion.Kind, _ i: BoardInput) -> LocalAnswer
    func reply(to mailID: String, _ i: BoardInput) -> ReplyDraft?
    /// La propuesta sigue valiendo: no pisa nada de lo que se sabe ahora, ni ha pasado, ni es de algo ya hecho.
    func stillFits(_ plan: WeekPlan, _ i: BoardInput) -> Bool
    /// Con lo que arrancaría «Empezar» esa tarea, en segundos. Nil: no se sabe.
    func startSeconds(_ taskID: String, _ i: BoardInput) -> Int?
    /// El plan de estudio de ese curso, entero. Nil si no existe o no tiene pasos.
    func plan(_ id: UUID, _ i: BoardInput) -> PlanBoard?
}

extension BoardMaking {
    public func stillFits(_ plan: WeekPlan, _ i: BoardInput) -> Bool { true }
    public func startSeconds(_ taskID: String, _ i: BoardInput) -> Int? { nil }
    public func plan(_ id: UUID, _ i: BoardInput) -> PlanBoard? { nil }
    public func courseProposal(_ i: BoardInput) -> CourseProposal? { nil }
}
