import Foundation
import NimbusCore

/// Lo elegido en «Editar widget».
struct WidgetChoice: Hashable {
    var course: UUID?
    var date: String?
    var name: String?
    var day: Date?

    /// Las fechas que no trae el deck y cambian lo que se ve: la línea de tiempo tiene que llegar hasta ellas.
    func dates(for kind: WidgetKind) -> [Date] { kind == .countdown ? [day].compactMap { $0 } : [] }
}

/// La última pulsación de «Lección hecha», que durante dos minutos se puede deshacer.
struct LessonPress: Codable, Hashable {
    static let undoWindow: TimeInterval = 120
    var course: UUID
    var action: UUID
    var at: Date
}

/// Qué enseña un widget a una hora: se decide aquí y se dibuja en `WidgetLayout`.
struct WidgetState {
    struct Countdown: Hashable { var number: String; var unit: String?; var title: String }
    struct Today {
        var hour: HourPiece?
        var task: DueTask?
        var person: WaitingPerson?
        /// Con los dos bloques vacíos: la frase que los sustituye.
        var empty: SayPiece?
    }
    enum Content {
        case say(SayPiece)
        case next(HourEvent)
        case free(FreePiece)
        case day([DayCap])
        case waiting(WaitingPerson)
        case due(DueTask)
        case countdown(Countdown)
        case face(SayPiece)
        case sky(SkyPiece)
        case ask([QuestionPiece])
        case today(Today)
        case course(CoursePiece, canUndo: Bool)
        case week(title: String, [NimbusCore.WeekColumn])
    }

    static let nothingPending = "No queda nada pendiente."
    /// Habla solo de la agenda: puede quedar una entrega o alguien esperando.
    static let nothingMore = "Nada más en la agenda."

    var kind: WidgetKind
    var content: Content
    var isSample: Bool
    /// «Leído a las 8:10».
    var read: String?
    var look: AppSettings.Look
    var now: Date
    var calendar: Calendar

    init(_ kind: WidgetKind, deck: WidgetDeck?, now: Date, calendar: Calendar, choice: WidgetChoice = WidgetChoice(), press: LessonPress? = nil) {
        self.kind = kind
        self.now = now
        self.calendar = calendar
        look = deck?.look ?? .automatic
        isSample = deck?.isSample ?? false
        content = Self.content(kind, deck: deck, now: now, calendar: calendar, choice: choice, press: press)
        let ownDate = kind == .countdown && choice.day != nil
        // El tiempo y los cursos no salen de las cuentas, y una fecha propia tampoco.
        if let deck, !ownDate, kind != .weather, kind != .course, !Self.isUndated(content) {
            read = WidgetText.read(deck.readAt, now: now, calendar: calendar)
        }
        if ownDate { isSample = false }
    }

    /// No enseña nada leído: sin renglón de lectura.
    private static func isUndated(_ content: Content) -> Bool {
        switch content {
        case .say: true
        case .ask(let questions): questions.isEmpty
        default: false
        }
    }

    private static func content(_ kind: WidgetKind, deck: WidgetDeck?, now: Date, calendar: Calendar, choice: WidgetChoice, press: LessonPress?) -> Content {
        // Una fecha propia no necesita a la app.
        if kind == .countdown, let day = choice.day { return countdown(name: choice.name, day: day, now: now, calendar: calendar) }
        guard let deck else { return .say(SayPiece(title: "Abre \(AppName.text)", detail: "Todavía no he leído nada.")) }
        let independent: Set<WidgetKind> = [.countdown, .weather, .ask, .course]
        if !deck.isConnected, !deck.isSample, !independent.contains(kind) {
            return .say(SayPiece(title: "Sin conectar", detail: "Abre \(AppName.text) y conecta Google."))
        }
        let expired = Content.say(SayPiece(title: expiredTitle(deck.readAt, now: now, calendar: calendar), detail: "Abre \(AppName.text) para actualizar."))
        func value<V>(_ track: Track<V>) -> V? { track.value(at: now) }

        switch kind {
        case .next:
            switch value(deck.next) {
            case .event(let e): return .next(e)
            case .say(let s): return .say(s)
            case nil: return expired
            }
        case .free:
            switch value(deck.free) {
            case .say(let s): return .say(s)
            case let piece?: return .free(piece)
            case nil: return expired
            }
        case .day:
            switch value(deck.day) {
            case .caps(let caps):
                if caps.contains(where: { $0.end > now }) { return .day(caps) }
                // La cara contenta, solo si tampoco queda entrega ni nadie esperando.
                var calm = false
                if case .say(let a)? = value(deck.due), case .say(let b)? = value(deck.waiting) { calm = a.face == .happy && b.face == .happy }
                return .say(SayPiece(title: nothingMore, face: calm ? .happy : .open))
            case .say(let s): return .say(s)
            case nil: return expired
            }
        case .waiting:
            switch value(deck.waiting) {
            case .person(let p): return .waiting(p)
            case .say(let s): return .say(s)
            case nil: return expired
            }
        case .due:
            switch value(deck.due) {
            case .task(let t): return .due(t)
            case .say(let s): return .say(s)
            case nil: return expired
            }
        case .countdown:
            let today = calendar.startOfDay(for: now)
            let upcoming = deck.dates.filter { $0.date >= today }
            let piece = deck.dates.first { $0.key == choice.date } ?? upcoming.first { $0.isExam } ?? upcoming.first
            guard let piece else { return .say(SayPiece(title: "Elige una fecha", detail: "Con «Editar widget».")) }
            let left = WidgetText.days(until: piece.date, now: now, calendar: calendar)
            return .countdown(Countdown(number: left.number, unit: left.unit.map { left.number == "1" ? "día" : $0 }, title: piece.title))
        case .face:
            return value(deck.mood).map(Content.face) ?? expired
        case .weather:
            switch value(deck.weather) {
            case .sky(let s): return .sky(s)
            case .say(let s): return .say(s)
            case nil: return expired
            }
        case .ask:
            return .ask(value(deck.questions) ?? [])
        case .today:
            var today = Today()
            guard let hour = value(deck.next), let due = value(deck.due), let waiting = value(deck.waiting) else { return expired }
            today.hour = hour
            if case .task(let t) = due { today.task = t }
            if case .person(let p) = waiting { today.person = p }
            if today.task == nil, today.person == nil, case .say(let a) = due, case .say(let b) = waiting {
                // Solo se afirma que no queda nada si las dos partes lo celebran; si no, la frase de la que no.
                today.empty = a.face == .happy && b.face == .happy ? SayPiece(title: nothingPending, face: .happy) : a.face == .happy ? b : a
            }
            return .today(today)
        case .course:
            guard let course = deck.courses.first(where: { $0.id == choice.course }) ?? deck.courses.first else {
                return .say(SayPiece(title: "Sin cursos", detail: "Añade uno en \(AppName.text)."))
            }
            let canUndo = press.map { $0.course == course.id && now >= $0.at.addingTimeInterval(-1) && now < $0.at.addingTimeInterval(LessonPress.undoWindow) } ?? false
            return .course(course, canUndo: canUndo)
        case .week:
            switch value(deck.week) {
            case .days(let title, let columns) where !columns.isEmpty: return .week(title: title, Array(columns.prefix(7)))
            case .say(let s): return .say(s)
            default: return expired
            }
        }
    }

    private static func countdown(name: String?, day: Date, now: Date, calendar: Calendar) -> Content {
        let left = WidgetText.days(until: day, now: now, calendar: calendar)
        let title = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return .countdown(Countdown(number: left.number, unit: left.unit.map { left.number == "1" ? "día" : $0 }, title: title.isEmpty ? "Tu fecha" : title))
    }

    private static func expiredTitle(_ readAt: Date?, now: Date, calendar: Calendar) -> String {
        guard let readAt else { return "Sin leer hace tiempo" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: readAt), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return "Sin leer desde hoy" }
        if days == 1 { return "Sin leer desde ayer" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = days < 7 ? "EEEE" : "d MMM"
        return "Sin leer desde el " + f.string(from: readAt)
    }

    // MARK: Lo que se toca y lo que se oye

    var link: WidgetLink {
        switch kind {
        case .next, .day, .due, .today: .today
        case .free, .countdown, .week: .week
        case .waiting: if case .waiting(let p) = content { p.link } else { .today }
        case .face: .window
        case .weather: .weather
        case .ask: .ask
        case .course: if case .course(let c, _) = content { .course(c.id) } else { .courses }
        }
    }

    /// La frase entera para VoiceOver. Los botones se leen aparte.
    var spoken: String {
        func sentence(_ parts: [String?]) -> String {
            parts.compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                .map { ".?!…".contains($0.last!) ? $0 : $0 + "." }.joined(separator: " ")
        }
        func hour(_ e: HourEvent) -> String {
            let name = e.isNow ? "\(e.title), hasta las \(e.clock)" : "\(e.title) a las \(e.clock)"
            return sentence(["\(name), \(WidgetText.spokenWhen(e, now: now))", e.place, e.note])
        }
        func say(_ s: SayPiece) -> String { sentence([s.title, s.detail]) }
        var text: String
        switch content {
        case .say(let s): text = say(s)
        case .next(let e): text = hour(e)
        case .free(.free(let until, let before)):
            let span = WidgetText.span(until: until, now: now)
            text = "\(Self.spokenSpan(span)) libres antes de \(before)."
        case .free(.busy(_, let clock, let after)): text = "Libre a las \(clock), al acabar \(after)."
        case .free(.say(let s)): text = say(s)
        case .day(let caps):
            let done = caps.filter { $0.end <= now }.count
            let left = caps.filter { $0.end > now }.map { "\($0.title) a las \($0.clock)" }
            text = sentence([done == 0 ? nil : done == 1 ? "1 cosa ya hecha" : "\(done) cosas ya hechas", "Queda " + left.joined(separator: ", ")])
        case .waiting(let p): text = sentence([p.title, p.detail, p.more > 0 ? "Y \(p.more) más" : nil])
        case .due(let t):
            let left = WidgetText.due(t.due, now: now, calendar: calendar)
            text = sentence(["\(t.title): \([left.number, left.unit].compactMap { $0 }.joined(separator: " ").lowercased())"])
        case .countdown(let c):
            text = sentence(["\(c.title): \([c.number, c.unit].compactMap { $0 }.joined(separator: " ").lowercased())"])
        case .face(let s): text = say(s)
        case .sky(let s): text = sentence(["\(s.degrees) grados en \(s.place)", s.line])
        case .ask: text = "Pregúntame algo."
        case .today(let t):
            var parts: [String?] = []
            switch t.hour {
            case .event(let e): parts.append(hour(e))
            case .say(let s): parts.append(say(s))
            case nil: break
            }
            if let task = t.task { parts.append("Entrega: \(task.title)" + (task.due.map { ", \(WidgetText.deadline($0, now: now, calendar: calendar).lowercased())" } ?? "")) }
            if let empty = t.empty { parts.append(say(empty)) }
            text = sentence(parts)
        case .course(let c, _):
            let finished = c.done >= c.total
            text = sentence([c.name, c.total == 0 ? "Sin lecciones" : finished ? "Terminado" : c.next, finished ? nil : "\(c.done) de \(c.total) \(c.isPlan ? "sesiones" : "lecciones")",
                             c.isPaused ? "En pausa" : nil])
        case .week(let title, let columns):
            text = sentence([title] + columns.map { $0.spoken + ($0.isToday ? ", hoy" : "") })
        }
        text = sentence([text, read, isSample ? "Datos de ejemplo" : nil])
        return text.replacingOccurrences(of: AppName.text, with: AppName.spoken)
    }

    private static func spokenSpan(_ span: (number: String, unit: String)) -> String {
        if span.unit == "min" { return "\(span.number) \(span.number == "1" ? "minuto" : "minutos")" }
        let hours = "\(span.number) \(span.number == "1" ? "hora" : "horas")"
        let minutes = span.unit.dropFirst(1).trimmingCharacters(in: .whitespaces)
        return minutes.isEmpty ? hours : "\(hours) y \(minutes) minutos"
    }
}
