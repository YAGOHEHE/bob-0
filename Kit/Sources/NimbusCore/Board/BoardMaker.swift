import Foundation

/// Las reglas de lo que enseña la ventana. Funciones puras: la hora y el calendario llegan en `BoardInput`.
public struct BoardMaker: BoardMaking {
    public init() {}

    static let classroomURL = URL(string: "https://classroom.google.com/")!
    static let calendarURL = URL(string: "https://calendar.google.com/")!
    static let gmailURL = URL(string: "https://mail.google.com/")!
    /// A cuánto del plazo vuelve lo marcado como hecho que Classroom no tiene.
    public static let turnInWarning: TimeInterval = 3 * 3600

    // MARK: Hoy

    public func today(_ i: BoardInput) -> TodayBoard {
        let f = BoardFacts(i)
        var board = TodayBoard(next: next(f), task: task(f))
        let waiting = waitingCards(f)
        board.waiting = waiting.first
        board.allWaiting = waiting
        addTall(&board, f)
        board.moreWaiting = max(0, waiting.count - 1)
        if board.task == nil && board.waiting == nil {
            board.empty = f.unreadSentence ?? f.nothingLeft
        }
        return board
    }

    func next(_ f: BoardFacts) -> NextCard? {
        let now = f.now
        // Lo que dura un día entero o más no es «lo siguiente».
        let current = f.busy.filter { $0.start <= now && $0.end > now && $0.end.timeIntervalSince($0.start) < 86400 }
            .max { ($0.start, $0.id) < ($1.start, $1.id) }
        var coming = f.upcomingOrDue
        if let c = coming, SpanishText.days(from: now, to: c.start, f.cal) > 6 { coming = nil }
        let event: DayEvent, isNow: Bool
        if let current, coming.map({ $0.start >= current.end && $0.start.timeIntervalSince(now) > 15 * 60 }) ?? true {
            (event, isNow) = (current, true)
        } else if let coming {
            (event, isNow) = (coming, false)
        } else {
            return nil
        }
        let when: String
        if isNow {
            when = "acaba en \(SpanishText.duration(max(1, f.minutes(until: event.end))))"
        } else if f.cal.isDate(event.start, inSameDayAs: now) {
            when = "en \(SpanishText.duration(max(1, f.minutes(until: event.start))))"
        } else {
            when = SpanishText.day(event.start, now: now, f.cal)
        }
        let place = BoardText.clipped(BoardFacts.place(event), to: 40)
        var lines = [SpanishText.capitalized([place, when].filter { !$0.isEmpty }.joined(separator: ", "))]
        let note = BoardText.clean(f.i.weatherNotes[event.id] ?? "", empty: "")
        if !note.isEmpty { lines.append(SpanishText.sentence(note)) }
        return NextCard(id: event.id, clock: SpanishText.clock(isNow ? event.end : event.start, f.cal), title: BoardText.clean(event.title),
                        lines: lines, url: event.url, isNow: isNow, tone: f.tone(title: event.title), start: event.start, end: event.end,
                        countdown: SpanishText.capitalized(when), place: place, note: note.isEmpty ? "" : SpanishText.sentence(note))
    }

    // MARK: Lo que toca

    func task(_ f: BoardFacts) -> TaskCard? {
        if let s = f.i.work.session {
            if let a = f.pending.first(where: { $0.id == s.taskID }) { return card(a, f) }
            if let c = f.course(taskID: s.taskID), c.doneLessons < c.totalLessons { return card(c, id: s.taskID, f) }
        }
        if let a = f.pending.first { return card(a, f) }
        // Una lección solo ocupa el sitio si no hay ninguna entrega de clase y el día dice que cabe.
        guard let suggestion = f.i.plan.suggestion, !f.i.snapshot.assignments.contains(where: { a in
            a.state == .pending && a.due.map { $0 >= f.now || SpanishText.days(from: $0, to: f.now, f.cal) <= 7 } != false
        }), let c = f.i.settings.courses.first(where: { $0.id == suggestion.courseID }), f.i.settings.isProposable(c) else { return nil }
        let id = "course:\(c.id.uuidString)"
        return f.i.work.done[id] == nil ? card(c, id: id, f) : nil
    }

    /// Con lo que arranca «Empezar» sin cálculo: 45 min, o hasta lo siguiente si llega antes (15 como poco).
    static func defaultSeconds(_ f: BoardFacts) -> Int {
        guard let free = f.knownLimit else { return 45 * 60 }
        return max(15, min(45, free.minutes)) * 60
    }

    public func startSeconds(_ taskID: String, _ i: BoardInput) -> Int? {
        let f = BoardFacts(i)
        if let left = i.work.left[taskID], left > 0 { return left }
        let minutes = i.work.minutes[taskID] ?? f.course(taskID: taskID)?.minutesPerLesson ?? 0
        return minutes > 0 ? minutes * 60 : Self.defaultSeconds(f)
    }

    private func card(_ a: Assignment, _ f: BoardFacts) -> TaskCard {
        let first: String
        if let due = a.due {
            let day = SpanishText.longDay(due, now: f.now, f.cal), hour = "a \(SpanishText.theClock(due, f.cal))"
            if due >= f.now { first = "Para \(day) \(hour)." }
            else if SpanishText.days(from: due, to: f.now, f.cal) > 1 { first = "Venció \(day)." }
            else { first = "Venció \(day) \(hour)." }
        } else {
            first = "Sin fecha de entrega."
        }
        let minutes = f.i.work.minutes[a.id].flatMap { $0 > 0 ? $0 : nil }
        return build(id: a.id, title: BoardText.clean(a.title), tone: f.tone(courseID: a.courseID), first: first, minutes: minutes, url: a.url, f)
    }

    /// Más larga, la práctica no cabe en la tarjeta.
    static let practiceLimit = 60

    private func card(_ c: Course, id: String, _ f: BoardFacts) -> TaskCard {
        let minutes = f.i.work.minutes[id] ?? c.minutesPerLesson
        let next = c.planNext
        return build(id: id, title: next?.short ?? BoardText.clean(c.name), tone: f.tone(course: c.id),
                     first: "\(SpanishText.capitalized(c.unit)) \(max(0, c.doneLessons) + 1) de \(c.totalLessons).",
                     practice: next.flatMap { $0.practice.isEmpty || $0.practice.count > Self.practiceLimit ? nil : SpanishText.sentence($0.practice) },
                     minutes: minutes > 0 ? minutes : nil, url: nil, f)
    }

    private func build(id: String, title: String, tone: Tone, first: String, practice: String? = nil, minutes: Int?, url: URL?, _ f: BoardFacts) -> TaskCard {
        let session = f.i.work.session.flatMap { $0.taskID == id ? $0 : nil }
        let left = session?.secondsLeft(now: f.now) ?? f.i.work.left[id].flatMap { $0 > 0 ? $0 : nil }
        let seconds = left ?? minutes.map { $0 * 60 } ?? Self.defaultSeconds(f)
        let needed = (seconds + 59) / 60
        func remaining() -> String { "\(needed == 1 ? "Te queda" : "Te quedan") \(SpanishText.duration(needed))." }
        var second: String?
        if session != nil {
            second = needed == 0 ? "Se ha acabado el tiempo." : remaining()
        } else if let r = f.reservation(id) {
            let day = f.cal.isDate(r.start, inSameDayAs: f.now) ? "" : SpanishText.longDay(r.start, now: f.now, f.cal) + " "
            second = "Reservado \(day)a \(SpanishText.theClock(r.start, f.cal))."
        } else if left != nil {
            second = remaining()
        } else if let practice {
            second = practice
        } else if let minutes {
            if let free = f.freeMinutes, free.minutes >= minutes { second = "Cabe antes de \(SpanishText.sentence(BoardText.named(free.before.title)))" }
            else { second = "Lleva \(SpanishText.sentence(SpanishText.duration(minutes)))" }
        } else if let free = f.freeMinutes, free.minutes >= 15 {
            second = "Tienes \(SpanishText.duration(free.minutes)) antes de \(SpanishText.sentence(BoardText.named(free.before.title)))"
        }
        return TaskCard(id: id, title: title, tone: tone, lines: [first, second].compactMap { $0 }, minutes: minutes,
                        isRunning: session != nil, endsAt: session.map { $0.startedAt.addingTimeInterval(Double($0.seconds)) },
                        startSeconds: seconds, url: url)
    }

    // MARK: Quien espera

    /// Por orden: el envío, lo hecho sin entregar, los correos y las invitaciones.
    /// `mails`: de cuántos correos se escribe la tarjeta.
    func waitingCards(_ f: BoardFacts, mails: Int = .max) -> [WaitingCard] {
        var cards: [WaitingCard] = []
        if let send = sendingCard(f.i.sending, f) { cards.append(send) }
        // La duda sobrevive a cerrar la app y a contestar a otra persona.
        for (id, _) in f.i.work.attempts.sorted(by: { ($0.value.at, $0.key) < ($1.value.at, $1.key) }) where id != f.i.sending.mailID {
            if let doubt = sendingCard(.unsure(mailID: id), f) { cards.append(doubt) }
        }

        for a in f.i.snapshot.assignments.sorted(by: { ($0.due ?? .distantFuture, $0.id) < ($1.due ?? .distantFuture, $1.id) })
        where a.state == .pending && f.i.work.done[a.id] != nil && !f.isSetAside("assignment", a.id) {
            guard let due = a.due, due.timeIntervalSince(f.now) <= Self.turnInWarning, SpanishText.days(from: due, to: f.now, f.cal) <= 7 else { continue }
            let day = SpanishText.day(due, now: f.now, f.cal)
            let when = due >= f.now ? "Vence \(f.cal.isDate(due, inSameDayAs: f.now) ? "" : day + " ")a \(SpanishText.theClock(due, f.cal))."
                : "Venció \(day)."
            cards.append(WaitingCard(id: "assignment:\(a.id)", title: Self.handIn(a.title), detail: "Classroom aún no la tiene. \(when)",
                                     actionTitle: "Abrir", action: .open(a.url ?? Self.classroomURL)))
        }

        for m in f.waitingMails.prefix(mails) { cards.append(mailCard(m, f)) }

        for item in f.i.plan.attention where item.kind == .event {
            let id = String(item.id.dropFirst("event:".count))
            guard !f.isSetAside("event", id), let e = f.events.first(where: { $0.id == id }), e.end > f.now else { continue }
            let day = SpanishText.longDay(e.start, now: f.now, f.cal)
            var detail = SpanishText.capitalized(e.isAllDay ? "\(day), sin responder." : "\(day) a \(SpanishText.theClock(e.start, f.cal)), sin responder.")
            if !e.isAllDay, let other = f.clashing(from: e.start, to: e.end).first(where: { $0.id != e.id }) {
                detail += " Choca con \(SpanishText.sentence(BoardText.named(other.title)))"
            }
            cards.append(WaitingCard(id: "event:\(e.id)", title: "Invitación: \(BoardText.clean(e.title))", detail: detail,
                                     actionTitle: "Responder", action: .open(e.url ?? Self.calendarURL)))
        }
        return cards
    }

    /// «Entrega Problemas del tema 7», sin repetirlo si el título ya empieza así.
    static func handIn(_ title: String) -> String {
        BoardText.folded(title).hasPrefix(" entrega") ? BoardText.clean(title) : "Entrega \(BoardText.clean(title))"
    }

    private func sendingCard(_ sending: SendingState, _ f: BoardFacts) -> WaitingCard? {
        guard let id = sending.mailID else { return nil }
        let mail = f.mail(id)
        let person = mail.map { BoardText.person($0.fromName) } ?? ""
        let to = person.isEmpty ? "" : " a \(person)"
        func card(_ title: String, _ detail: String, _ button: String, _ action: WaitingCard.Action, dismiss: Bool) -> WaitingCard {
            WaitingCard(id: "send:\(id)", title: title, detail: detail, actionTitle: button, action: action, canDismiss: dismiss)
        }
        let gmail = mail?.url ?? Self.gmailURL
        switch sending {
        case .idle, .sent: return nil
        case .holding: return card("Enviando la respuesta\(to)", "Aún puedes deshacerlo.", "Deshacer", .undoSend, dismiss: false)
        case .sending: return card("Enviando la respuesta\(to)", "Ya no se puede deshacer.", "Ver en Gmail", .open(gmail), dismiss: false)
        case .failed(_, let reason):
            let why = BoardText.clean(reason, empty: "")
            let detail = why.isEmpty ? "El texto está guardado." : "\(SpanishText.sentence(why)) El texto está guardado."
            return card("No se ha enviado la respuesta\(to)", detail, "Reintentar", .retrySend, dismiss: true)
        case .unsure:
            return card("No sé si ha salido la respuesta\(to)", "Míralo en Gmail antes de repetir.", "Abrir Gmail", .open(gmail), dismiss: true)
        case .needsPermission:
            return card("Falta tu permiso para enviar", "La respuesta\(to) está guardada.", "Dar permiso", .givePermission, dismiss: true)
        }
    }

    private static let meetings = ["tutoría", "reunión", "llamada", "clase", "cita", "comida", "café", "entrevista", "revisión", "ensayo", "partido", "cena"]

    private func mailCard(_ m: MailItem, _ f: BoardFacts) -> WaitingCard {
        let person = BoardText.person(m.fromName)
        let who = person.isEmpty ? BoardText.clean(m.fromAddress, empty: "alguien") : person
        let subject = BoardText.clean(m.subject, empty: "Sin asunto")
        let title: String, detail: String
        if let quote = f.quote(m) {
            let when = "\(SpanishText.longDay(quote.date, now: f.now, f.cal)) a \(SpanishText.theClock(quote.date, f.cal))"
            let folded = BoardText.folded(subject)
            if let noun = Self.meetings.first(where: { folded.contains(BoardText.folded($0)) }) {
                title = "¿\(SpanishText.capitalized(noun)) con \(who) \(when)?"
            } else {
                title = "¿Quedas con \(who) \(when)?"
            }
            if f.i.snapshot.hasData(.calendar), let other = f.clashing(from: quote.date, to: quote.end).first {
                detail = "Choca con \(SpanishText.sentence(BoardText.named(other.title)))"
            } else {
                detail = f.unknown(until: quote.end) ?? "No choca con tu calendario."
            }
        } else {
            title = BoardText.clipped(subject, to: 70)
            detail = "Te escribe \(SpanishText.sentence(who))"
        }
        return WaitingCard(id: "mail:\(m.id)", title: title, detail: detail, actionTitle: "Responder", action: .reply(mailID: m.id))
    }
}
