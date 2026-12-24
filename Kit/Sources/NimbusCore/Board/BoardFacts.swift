import Foundation

/// Lo que varias pantallas deducen igual de los datos. Se calcula una vez por llamada.
struct BoardFacts {
    let i: BoardInput
    var now: Date { i.now }
    var cal: Calendar { i.calendar }
    let today: Date
    /// Sin los rechazados, por comienzo.
    let events: [DayEvent]
    /// Hay algo de Calendar y es de ahora.
    let calendarRead: Bool
    /// Además, entero: solo entonces se puede decir «no choca» o «tienes 2 h».
    let calendarWhole: Bool
    /// Hasta aquí llega lo leído de Calendar.
    let horizon: Date
    /// Las tres fuentes leídas enteras: solo entonces se puede decir «nada» o «libre».
    let allRead: Bool
    /// De cuándo es lo más viejo, si ya no dice cómo está ahora.
    let stale: Date?
    /// Entregas sin entregar ni marcar aquí, la que toca primero.
    let pending: [Assignment]

    /// Las citas ya leídas de los correos, para quien calcula muchas horas seguidas. Nil: se leen cada vez.
    private let quotes: [String: MailQuote]?

    /// Un plazo de Coursera no ocupa: ni choca ni corta el rato. Se pregunta muchas veces: se saca una.
    let busy: [DayEvent]
    /// Los correos que te necesitan y siguen sin resolver, en el orden del plan.
    let waitingMails: [MailItem]
    /// Las clases, por orden de `courseID`. Se piden por cada evento: se sacan una vez.
    private let classes: [(id: String, name: String)]

    init(_ i: BoardInput, quotes: [String: MailQuote]? = nil) {
        self.i = i
        self.quotes = quotes
        let cal = i.calendar, now = i.now, today = cal.startOfDay(for: now)
        self.today = today
        events = i.snapshot.events.filter { $0.response != .declined }.sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
        func old(_ s: Source) -> Date? {
            guard !i.snapshot.isSample, i.snapshot.hasData(s), let last = i.snapshot.statuses[s]?.lastSuccess,
                  now.timeIntervalSince(last) > Snapshot.staleAfter else { return nil }
            return last
        }
        stale = Snapshot.readSources.compactMap(old).min()
        calendarRead = i.snapshot.hasData(.calendar) && old(.calendar) == nil
        calendarWhole = i.snapshot.isRead(.calendar) && old(.calendar) == nil
        let read = i.snapshot.isSample ? now : i.snapshot.statuses[.calendar]?.lastSuccess ?? now
        horizon = cal.date(byAdding: .day, value: Snapshot.calendarDays, to: cal.startOfDay(for: read)) ?? now
        allRead = stale == nil && Snapshot.readSources.allSatisfy { i.snapshot.isRead($0) }
        // Solo se ve una. Primero lo que aún llega a tiempo, hoy o en 48 h; después lo que ya venció, de lo último a lo más viejo; luego el resto.
        // Los límites de día se sacan una vez: preguntárselos al calendario por cada entrega cuesta.
        let weekAgo = cal.date(byAdding: .day, value: -7, to: today) ?? today.addingTimeInterval(-7 * 86400)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86400)
        func rank(_ a: Assignment) -> (Int, TimeInterval, String) {
            guard let due = a.due else { return (3, 0, a.id) }
            let left = due.timeIntervalSince(now)
            if left < 0 { return (1, -left, a.id) }
            return (left <= 48 * 3600 || due < tomorrow ? 0 : 2, left, a.id)
        }
        busy = events.filter { $0.isBusy && !$0.isAllDay && $0.end > $0.start && $0.source != .coursera }
        var names: [String: String] = [:]
        for a in i.snapshot.assignments { names[a.courseID] = a.courseName }
        classes = names.sorted { $0.key < $1.key }.map { ($0.key, BoardText.folded($0.value)) }
        pending = i.snapshot.assignments
            .filter { a in a.state == .pending && i.work.done[a.id] == nil && a.due.map { $0 >= weekAgo } != false }
            .sorted { rank($0) < rank($1) }
        var mails: [String: MailItem] = [:]
        for m in i.snapshot.mails where mails[m.id] == nil { mails[m.id] = m }
        waitingMails = i.plan.attention.compactMap { item in
            guard item.kind == .mail else { return nil }
            let id = String(item.id.dropFirst("mail:".count))
            guard i.work.answered[id] == nil, i.work.attempts[id] == nil, !Self.isSetAside("mail", id, i), i.sending.mailID != id else { return nil }
            return mails[id]
        }
    }

    func dayStart(_ offset: Int, from date: Date? = nil) -> Date {
        cal.startOfDay(for: cal.date(byAdding: .day, value: offset, to: date ?? today) ?? today.addingTimeInterval(Double(offset) * 86400))
    }

    // MARK: Colores

    private static let cycle: [Tone] = [.orange, .yellow, .mint]

    func tone(courseID: String) -> Tone {
        classes.firstIndex { $0.id == courseID }.map { Self.cycle[$0 % Self.cycle.count] } ?? .cream
    }
    /// El de la clase cuyo nombre contiene o que lo contiene; si caben varias, la de nombre más largo.
    func tone(title: String) -> Tone {
        let t = BoardText.folded(title)
        guard t.count >= 5 else { return .cream }
        var best: (index: Int, length: Int)?
        for (index, c) in classes.enumerated() {
            let n = c.name
            guard n.count >= 5, t.contains(n) || n.contains(t), n.count > (best?.length ?? 0) else { continue }
            best = (index, n.count)
        }
        return best.map { Self.cycle[$0.index % Self.cycle.count] } ?? .cream
    }
    func tone(taskID: String) -> Tone {
        if let a = i.snapshot.assignments.first(where: { $0.id == taskID }) { return tone(courseID: a.courseID) }
        if let c = course(taskID: taskID) { return tone(course: c.id) }
        return .cream
    }
    /// El primero con fecha, `paper`; los empezados, por turno; los demás, `veil`.
    func tone(course id: UUID) -> Tone {
        let courses = i.settings.courses
        if dated?.id == id { return .paper }
        var turn = 0
        for c in courses where c.id != dated?.id && c.doneLessons > 0 {
            if c.id == id { return Self.cycle[turn % Self.cycle.count] }
            turn += 1
        }
        return .veil
    }
    /// El curso con fecha que aún se puede seguir.
    var dated: Course? {
        i.settings.courses.first { $0.suggestedDate != nil && i.settings.isProposable($0) }
    }
    func course(taskID: String) -> Course? {
        guard taskID.hasPrefix("course:") else { return nil }
        return i.settings.courses.first { "course:\($0.id.uuidString)".caseInsensitiveCompare(taskID) == .orderedSame }
    }

    // MARK: Reservas

    /// Las de tareas que siguen pendientes.
    var reserved: [WorkBlock] {
        i.work.reserved.filter { b in
            if i.work.done[b.taskID] != nil || b.end <= b.start { return false }
            // Un curso, o preparar un evento: nada los da por entregados.
            if b.taskID.hasPrefix("course:") || b.taskID.hasPrefix("event:") { return true }
            if let a = i.snapshot.assignments.first(where: { $0.id == b.taskID }) { return a.state == .pending }
            // Si Classroom no se ha podido leer, que no esté no significa que se haya entregado.
            return !i.snapshot.hasData(.classroom)
        }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
    func reservation(_ taskID: String) -> WorkBlock? { reserved.first { $0.taskID == taskID && $0.end > now } }

    // MARK: Lo que ocupa

    func clashing(from: Date, to: Date) -> [DayEvent] {
        // Van por comienzo: a partir de `to` ya no choca ninguno.
        busy.prefix { $0.start < to }.filter { $0.end > from }
    }

    /// Lo siguiente con hora que ocupa y aún no ha empezado.
    var upcoming: DayEvent? { busy.first { $0.start > now } }
    /// Lo mismo, contando los plazos de Coursera: también vienen con hora.
    var upcomingOrDue: DayEvent? {
        events.first { $0.isBusy && !$0.isAllDay && $0.start > now && ($0.end > $0.start || $0.source == .coursera) }
    }

    /// Minutos hasta lo siguiente de hoy. Nil si no se sabe, no hay más o ya se está en algo.
    var freeMinutes: (minutes: Int, before: DayEvent)? { calendarWhole ? knownLimit : nil }

    /// Hasta lo siguiente que se conoce, aunque falte algo por leer. Sirve para parar a tiempo, no para prometerlo.
    var knownLimit: (minutes: Int, before: DayEvent)? {
        guard let next = upcoming, cal.isDate(next.start, inSameDayAs: now),
              !busy.contains(where: { $0.start <= now && $0.end > now && $0.end.timeIntervalSince($0.start) < 86400 }) else { return nil }
        return (minutes(until: next.start), next)
    }
    /// Contando desde el minuto en curso, como el reloj que se ve.
    func minutes(until date: Date) -> Int {
        let minute = (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60
        return max(0, Int((date.timeIntervalSinceReferenceDate - minute) / 60))
    }

    // MARK: Correos

    /// Lo aplazado y lo resuelto, con su id de tarjeta o el suelto.
    func isSetAside(_ kind: String, _ id: String) -> Bool { Self.isSetAside(kind, id, i) }
    private static func isSetAside(_ kind: String, _ id: String, _ i: BoardInput) -> Bool {
        for key in ["\(kind):\(id)", id] {
            if i.work.handled[key] != nil { return true }
            if let until = i.work.snoozed[key], until > i.now { return true }
        }
        return false
    }
    func mail(_ id: String) -> MailItem? { i.snapshot.mails.first { $0.id == id } }
    func quote(_ m: MailItem) -> MailQuote? {
        if let quotes { return quotes[m.id].flatMap { $0.date > now ? $0 : nil } }
        return MailQuote.find(subject: m.subject, snippet: m.snippet, sent: m.date, now: now, calendar: cal)
    }

    /// El sitio de un evento, en un renglón y sin punto final. Un enlace no es un sitio.
    static func place(_ e: DayEvent) -> String {
        let text = BoardText.clean(e.location ?? "", empty: "")
        let plain = text.replacingOccurrences(of: #"(?i)\b(https?://|www\.)\S+"#, with: "", options: .regularExpression)
        let place = BoardText.clean(plain, empty: "").trimmingCharacters(in: CharacterSet(charactersIn: " .,;:|-()<>"))
        return place.isEmpty && plain != text ? online : place
    }

    private static let online = "en línea"
    /// Una videollamada: no hay que salir de casa.
    static func isOnline(_ e: DayEvent) -> Bool { place(e) == online }

    // MARK: Lo que no se ha leído

    private var staleSentence: String? {
        stale.map { "Lo último que he leído es de \(SpanishText.day($0, now: now, cal)) a \(SpanishText.theClock($0, cal))." }
    }
    /// Por qué no se puede contar con Calendar. Nil si se ha leído, aunque sea en parte.
    var calendarProblem: String? {
        if calendarRead { return nil }
        return i.snapshot.hasData(.calendar) ? staleSentence : noCalendar
    }
    private var noCalendar: String {
        i.snapshot.statuses[.calendar]?.state == .failed(SourceStatus.noCalendars) ? SourceStatus.noCalendars : "No he podido leer Calendar."
    }
    /// Classroom se leyó, pero hace demasiado.
    var unreadClassroom: String? {
        guard let last = i.snapshot.statuses[.classroom]?.lastSuccess, !i.snapshot.isSample, now.timeIntervalSince(last) > Snapshot.staleAfter else { return nil }
        return staleSentence
    }
    /// «No choca» solo si se ha leído ese rato entero. Nil: se puede decir.
    func unknown(until end: Date) -> String? {
        if !i.snapshot.hasData(.calendar) { return noCalendar }
        if !calendarRead { return "No sé si choca con tu calendario." }
        if end > horizon { return "Aún no he leído ese día de tu calendario." }
        return calendarWhole ? nil : "No he podido leer todo tu calendario."
    }
    /// Cuando no hay nada a la vista y se ha leído todo.
    var nothingLeft: String {
        i.work.snoozed.values.contains { $0 > now } ? "No queda nada para ahora." : "No queda nada pendiente."
    }

    /// Nil si las tres fuentes se han leído enteras.
    var unreadSentence: String? {
        let s = i.snapshot, unread = s.unreadSources
        if !unread.isEmpty {
            if unread.count == Snapshot.readSources.count, unread.allSatisfy({ (s.statuses[$0]?.state ?? .notConnected) == .notConnected }) {
                return "Conecta Google para ver tu día."
            }
            if unread == [.calendar], s.statuses[.calendar]?.state == .failed(SourceStatus.noCalendars) { return SourceStatus.noCalendars }
            return "No he podido leer \(SpanishText.nor(unread.map(SpanishText.sourceName)))."
        }
        if let staleSentence { return staleSentence }
        if s.partialProblems.isEmpty { return nil }
        let why = s.partialProblems.map { BoardText.clean($0, empty: "") }.filter { !$0.isEmpty }.joined(separator: " ")
        return why.isEmpty ? "No he podido leerlo todo." : why
    }
}
