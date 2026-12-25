import Foundation

/// De dónde sale un dato. Coursera no tiene API para alumnos: sus fechas llegan por Google Calendar.
public enum Source: String, Codable, Sendable, CaseIterable, Hashable { case calendar, classroom, gmail, coursera }

public struct DayEvent: Codable, Sendable, Hashable, Identifiable {
    public enum Response: String, Codable, Sendable { case accepted, tentative, needsAction, declined, none }
    public var id: String
    public var source: Source
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// Falso si en el calendario está marcado como "disponible".
    public var isBusy: Bool
    public var response: Response
    public var location: String?
    public var url: URL?
    public var calendarID: String
    public var calendarName: String
    public var colorHex: String?
    public init(id: String, source: Source = .calendar, title: String, start: Date, end: Date, isAllDay: Bool = false, isBusy: Bool = true, response: Response = .none, location: String? = nil, url: URL? = nil, calendarID: String = "", calendarName: String = "", colorHex: String? = nil) {
        self.id = id; self.source = source; self.title = title; self.start = start; self.end = end; self.isAllDay = isAllDay; self.isBusy = isBusy; self.response = response
        self.location = location; self.url = url; self.calendarID = calendarID; self.calendarName = calendarName; self.colorHex = colorHex
    }
}

public struct Assignment: Codable, Sendable, Hashable, Identifiable {
    public enum State: String, Codable, Sendable { case pending, turnedIn, returned }
    public var id: String
    public var courseID: String
    public var courseName: String
    public var title: String
    /// Nil si quien da la clase no puso fecha.
    public var due: Date?
    public var state: State
    public var url: URL?
    public init(id: String, courseID: String, courseName: String, title: String, due: Date?, state: State = .pending, url: URL? = nil) {
        self.id = id; self.courseID = courseID; self.courseName = courseName; self.title = title; self.due = due; self.state = state; self.url = url
    }
}

/// Solo cabeceras y el extracto que da Gmail. El cuerpo del correo no se pide, y el extracto no se guarda en disco.
public struct MailItem: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var threadID: String
    public var fromName: String
    public var fromAddress: String
    public var subject: String
    public var snippet: String
    public var date: Date
    public var isUnread: Bool
    /// Pistas para decidir si te necesita; las rellena quien lee Gmail.
    public var isDirect: Bool
    public var isBulk: Bool
    public var isLastFromMe: Bool
    public var isImportant: Bool
    public var url: URL?
    /// A dónde iría la respuesta si el correo pide otra dirección que la de quien escribe (`Reply-To`). Nil: a quien escribe.
    public var replyTo: [String]?
    public init(id: String, threadID: String, fromName: String, fromAddress: String, subject: String, snippet: String, date: Date, isUnread: Bool = true, isDirect: Bool = true, isBulk: Bool = false, isLastFromMe: Bool = false, isImportant: Bool = false, url: URL? = nil, replyTo: [String]? = nil) {
        self.id = id; self.threadID = threadID; self.fromName = fromName; self.fromAddress = fromAddress; self.subject = subject; self.snippet = snippet; self.date = date
        self.isUnread = isUnread; self.isDirect = isDirect; self.isBulk = isBulk; self.isLastFromMe = isLastFromMe; self.isImportant = isImportant; self.url = url; self.replyTo = replyTo
    }
}

/// Un curso que haces por tu cuenta. El avance lo cuenta la persona, no se lee de Coursera.
public struct Course: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var totalLessons: Int
    /// Solo se cambia con `setDone`, que apunta cuándo: así se puede juntar con otro aparato.
    public private(set) var doneLessons: Int
    /// Cuándo se dijo por última vez. Nil: viene del contador de antes y no se sabe.
    public private(set) var doneAt: Date?
    /// La última vez que la persona deshizo o bajó el número. Nil: nunca se ha corregido.
    public private(set) var correctedAt: Date?
    public var minutesPerLesson: Int
    /// Fecha que propone Coursera. Es orientativa: nunca va por delante de una entrega de clase.
    public var suggestedDate: Date?
    public var isPaused: Bool
    /// Los pasos de un plan de estudio. Vacío en un curso normal; con pasos, `totalLessons` es la suma de sus sesiones.
    public var steps: [StudyStep]
    /// El plan que ya incluye este curso: mientras siga vivo, se propone el plan y no el curso.
    public var partOf: UUID?
    public init(id: UUID = UUID(), name: String, totalLessons: Int, doneLessons: Int = 0, minutesPerLesson: Int = 35, suggestedDate: Date? = nil, isPaused: Bool = false, steps: [StudyStep] = [], partOf: UUID? = nil) {
        self.id = id; self.name = name; self.totalLessons = steps.isEmpty ? totalLessons : steps.reduce(0) { $0 + $1.sessions }
        self.doneLessons = doneLessons; self.minutesPerLesson = minutesPerLesson; self.suggestedDate = suggestedDate; self.isPaused = isPaused
        self.steps = steps; self.partOf = partOf
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name), totalLessons: try c.decode(Int.self, forKey: .totalLessons),
                  doneLessons: try c.decode(Int.self, forKey: .doneLessons), minutesPerLesson: try c.decode(Int.self, forKey: .minutesPerLesson),
                  suggestedDate: try c.decodeIfPresent(Date.self, forKey: .suggestedDate), isPaused: try c.decode(Bool.self, forKey: .isPaused),
                  steps: (try? c.decodeIfPresent([Loose<StudyStep>].self, forKey: .steps))?.compactMap(\.value) ?? [], partOf: (try? c.decodeIfPresent(UUID.self, forKey: .partOf)) ?? nil)
        // Lo guardado solo con el contador se convierte solo: el número vale, sin hora.
        doneAt = (try? c.decodeIfPresent(Date.self, forKey: .doneAt)) ?? nil
        correctedAt = (try? c.decodeIfPresent(Date.self, forKey: .correctedAt)) ?? nil
    }

    /// La única puerta para cambiar el avance. Bajar el número cuenta como corregirlo, salvo que solo sea recortar
    /// porque el curso tiene menos lecciones (`byHand: false`). `undoing`: el curso de antes de una bajada que se deshace.
    public mutating func setDone(_ done: Int, at date: Date, byHand: Bool = true, undoing previous: Course? = nil) {
        guard done != doneLessons else { return }
        // Una hora anterior a la ya apuntada (una pulsación que llega tarde, o el reloj del otro aparato adelantado) no la
        // echa atrás ni la repite: al juntar tiene que constar que esto es posterior.
        let date = max(date, doneAt?.addingTimeInterval(0.001) ?? date)
        if let previous, done > doneLessons, previous.doneLessons == done { correctedAt = previous.correctedAt }
        else if byHand, done < doneLessons { correctedAt = date }
        doneLessons = done
        doneAt = date
    }

    /// Lo guardado por una versión de antes, que solo escribe el número: se le devuelve la hora que consta en `known`.
    /// Con otro número, se avanzó o se bajó allí, y la hora es la del archivo.
    mutating func recallProgress(_ known: Course.Progress, writtenAt: Date) {
        guard doneAt == nil else { return }
        if known.done == doneLessons { (doneAt, correctedAt) = (known.at, known.correctedAt); return }
        let date = max(writtenAt, known.at?.addingTimeInterval(0.001) ?? writtenAt)
        doneAt = date
        correctedAt = doneLessons < known.done ? date : known.correctedAt
    }

    struct Progress: Codable, Hashable { var done: Int; var at: Date?; var correctedAt: Date? }
    var recorded: Progress { Progress(done: doneLessons, at: doneAt, correctedAt: correctedAt) }

    /// Junta el avance de dos aparatos: si el número es el mismo, vale; si no, gana el mayor,
    /// salvo que el menor lo haya corregido la persona después de que se dijera el mayor.
    mutating func joinProgress(of other: Course) {
        if other.doneLessons == doneLessons {
            doneAt = [doneAt, other.doneAt].compactMap { $0 }.max()
            correctedAt = [correctedAt, other.correctedAt].compactMap { $0 }.max()
            return
        }
        let big = other.doneLessons > doneLessons ? other : self, small = other.doneLessons > doneLessons ? self : other
        let winner = (small.correctedAt ?? .distantPast) > (big.doneAt ?? .distantPast) ? small : big
        (doneLessons, doneAt, correctedAt) = (winner.doneLessons, winner.doneAt, winner.correctedAt)
    }

    /// El curso sin su avance: para saber si ha cambiado lo demás.
    var definition: Course {
        var c = self
        (c.doneLessons, c.doneAt, c.correctedAt) = (0, nil, nil)
        return c
    }
    public var isPlan: Bool { !steps.isEmpty }
    public var progress: Double { totalLessons > 0 ? min(1, max(0, Double(doneLessons) / Double(totalLessons))) : 0 }
}

public struct SourceStatus: Codable, Sendable, Hashable {
    public enum State: Codable, Sendable, Hashable {
        case notConnected, ok, offline
        /// El permiso caducó o se retiró: hay que volver a conectar.
        case needsReconnect
        /// Se conectó sin marcar la casilla de esta fuente.
        case missingPermission
        /// Error ajeno a la persona. El texto es para mostrar, en español y sin datos privados.
        case failed(String)
        /// Leída en parte: falta un calendario o una clase. El texto dice qué falta.
        case partial(String)
    }
    /// Motivo de `failed` cuando no hay nada que leer en Calendar. Las frases lo dicen tal cual.
    public static let noCalendars = "No hay ningún calendario marcado en Google Calendar."
    public var state: State
    public var lastSuccess: Date?
    public init(state: State, lastSuccess: Date? = nil) { self.state = state; self.lastSuccess = lastSuccess }
}

/// Foto completa de lo leído. Es lo único que ven la ventana, los avisos y los widgets.
public struct Snapshot: Codable, Sendable, Hashable {
    public var generatedAt: Date
    /// Verdadero con los datos de ejemplo: la interfaz tiene que decirlo siempre.
    public var isSample: Bool
    public var events: [DayEvent]
    public var assignments: [Assignment]
    public var mails: [MailItem]
    public var statuses: [Source: SourceStatus]
    /// La zona del Mac al leer. Lo de todo el día empieza a su medianoche, que en otra zona cae en la víspera.
    public var timeZone: String?
    /// Días de calendario que se leen, contando hoy. Más allá no se sabe qué hay.
    public static let calendarDays = 15
    /// Se lee cada pocos minutos: pasado este rato, el Mac ha estado dormido o la app cerrada, y lo leído ya no dice cómo está ahora.
    public static let staleAfter: TimeInterval = 2 * 3600
    public init(generatedAt: Date, isSample: Bool = false, events: [DayEvent] = [], assignments: [Assignment] = [], mails: [MailItem] = [], statuses: [Source: SourceStatus] = [:]) {
        self.generatedAt = generatedAt; self.isSample = isSample; self.events = events; self.assignments = assignments; self.mails = mails; self.statuses = statuses
    }

    /// La misma foto vista desde otra zona: lo de todo el día sigue en su fecha.
    public func moved(to calendar: Calendar) -> Snapshot {
        guard timeZone != calendar.timeZone.identifier else { return self }
        var moved = self
        moved.timeZone = calendar.timeZone.identifier
        guard let name = timeZone, let zone = TimeZone(identifier: name) else { return moved }
        var from = Calendar(identifier: .gregorian), to = from
        from.timeZone = zone
        to.timeZone = calendar.timeZone
        func same(_ d: Date) -> Date { to.date(from: from.dateComponents([.year, .month, .day], from: d)) ?? d }
        for i in moved.events.indices where moved.events[i].isAllDay {
            moved.events[i].start = same(moved.events[i].start)
            moved.events[i].end = same(moved.events[i].end)
        }
        return moved
    }
}
