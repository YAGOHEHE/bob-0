import Foundation

/// Decide qué enseña cada widget a cada hora. Usa las reglas de la ventana, así que dicen lo mismo. Pura.
public struct WidgetDeckMaker: Sendable {
    static let maximumInstants = 120
    static let maximumDates = 12

    public static func make(snapshot: Snapshot?, settings: AppSettings, work: WorkBook, weatherNotes: [String: String], weather: Track<WeatherPiece>,
                            isConnected: Bool, applied: [UUID], now: Date, calendar: Calendar) -> WidgetDeck {
        let isSample = snapshot?.isSample ?? false
        // El ejemplo se ve sin conectar nada.
        let linked = isConnected || isSample
        let read = linked ? snapshot : nil
        let settings = sanitized(settings)
        let source = sanitized(read ?? Snapshot(generatedAt: now))
        let notes = weatherNotes.mapValues { WidgetPrivacy.clean($0) }

        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today.addingTimeInterval(Double(offset) * 86400) }
        var until = day(isSample ? 1 : 2)
        var instants = [now]
        if read != nil {
            instants += changes(source, settings: settings, work: work, now: now, until: until, calendar: calendar)
            // Lo que no cabe no se da por sabido: la línea acaba ahí.
            if instants.count > maximumInstants {
                until = instants[maximumInstants]
                instants.removeSubrange(maximumInstants...)
            }
        }

        let maker = BoardMaker()
        let fresh = Snapshot.readSources.filter { s in source.statuses[s]?.lastSuccess.map { now.timeIntervalSince($0) <= Snapshot.staleAfter } ?? false }
        let quotes = Dictionary(source.mails.compactMap { m in
            MailQuote.find(subject: m.subject, snippet: "", sent: m.date, now: now, calendar: calendar).map { (m.id, $0) }
        }, uniquingKeysWith: { a, _ in a })
        let missing: SayPiece? = !linked ? SayPiece(title: "Sin conectar", detail: "Abre \(AppName.text) y conecta Google.")
            : read == nil ? SayPiece(title: "Abre \(AppName.text)", detail: "Todavía no he leído nada.") : nil

        /// Lo de un instante. Lo de días anteriores ya no cambia nada de él.
        @Sendable func facts(at t: Date) -> BoardFacts {
            var current = source
            let start = calendar.startOfDay(for: t)
            current.events = source.events.filter { $0.end >= start || $0.start >= start }
            // Lo que ahora está al día se da por leído entonces: si no, a las dos horas todo sería «no lo sé».
            for s in fresh { current.statuses[s]?.lastSuccess = t }
            let plan = DayPlanner().plan(current, settings: settings, now: t, calendar: calendar)
            return BoardFacts(BoardInput(snapshot: current, plan: plan, settings: settings, work: work, weatherNotes: notes, now: t, calendar: calendar), quotes: quotes)
        }

        let first = facts(at: now)
        let courses = coursePieces(first)
        let dates = linked ? datePieces(first, events: source.events) : []
        // Las columnas de las semanas que tocan, antes de repartir el trabajo.
        var weeks = WeekLoads()
        if missing == nil { for t in instants { weeks.add(facts: first, day: calendar.startOfDay(for: t), events: source.events) } }
        let loads = weeks

        @Sendable func instant(_ t: Date) -> Instant {
            let f = facts(at: t)
            var questions = maker.suggestions(f).map(question)
            if let missing {
                questions.removeAll { $0.key == .clash }
                return Instant(next: .say(missing), free: .say(missing), day: .say(missing), waiting: .say(missing), due: .say(missing),
                               mood: missing, questions: questions, week: .say(missing))
            }
            // Solo se escribe la primera; de las demás basta con saber cuántas son. Los envíos no van a los widgets.
            var cards = maker.waitingCards(f, mails: 1)
            cards.removeAll { $0.id.hasPrefix("send:") }
            let count = cards.count + max(0, f.waitingMails.count - 1)
            return Instant(next: next(f, maker: maker), free: free(f), day: dayPiece(f), waiting: waiting(f, cards: cards, count: count), due: due(f),
                           mood: mood(f, waiting: count), questions: questions, week: loads.piece(f))
        }
        // Cada instante va por su cuenta: en paralelo, un día muy lleno no hace esperar.
        let done = Results(count: instants.count)
        let times = instants
        DispatchQueue.concurrentPerform(iterations: times.count) { done.set($0, instant(times[$0])) }
        let pieces = Array(zip(instants, done.all))

        func track<V>(_ value: (Instant) -> V) -> Track<V> { Track(pieces.map { Beat(from: $0.0, value: value($0.1)) }, until: until) }
        let lastRead = isSample ? nil : Snapshot.readSources.compactMap { read?.statuses[$0]?.lastSuccess }.max()
        return WidgetDeck(isSample: isSample, isConnected: isConnected, look: settings.look, readAt: lastRead,
                          next: track(\.next), free: track(\.free), day: track(\.day), waiting: track(\.waiting), due: track(\.due), mood: track(\.mood),
                          weather: sanitized(weather), questions: track(\.questions), week: track(\.week), courses: courses, dates: dates, applied: applied)
    }

    private final class Results: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Instant?]
        init(count: Int) { values = Array(repeating: nil, count: count) }
        func set(_ i: Int, _ value: Instant) { lock.withLock { values[i] = value } }
        var all: [Instant] { lock.withLock { values.compactMap { $0 } } }
    }

    private struct Instant: Sendable {
        var next: HourPiece
        var free: FreePiece
        var day: DayPiece
        var waiting: WaitingPiece
        var due: DuePiece
        var mood: SayPiece
        var questions: [QuestionPiece]
        var week: WeekPiece
    }

    // MARK: Privacidad

    private static func sanitized(_ settings: AppSettings) -> AppSettings {
        var settings = settings
        for i in settings.courses.indices { settings.courses[i].name = WidgetPrivacy.clean(settings.courses[i].name) }
        return settings
    }

    /// Antes de decidir nada: sin extractos y sin enlaces ni direcciones en lo que se va a escribir. Los identificadores se quedan, pero no salen.
    private static func sanitized(_ s: Snapshot) -> Snapshot {
        var s = s
        for i in s.events.indices {
            s.events[i].title = WidgetPrivacy.clean(s.events[i].title)
            // El sitio de una videollamada suele ser su enlace, a veces con la contraseña dentro: entero fuera.
            if let place = s.events[i].location { s.events[i].location = WidgetPrivacy.carriesLink(place) ? nil : WidgetPrivacy.clean(place, limit: 40) }
            s.events[i].url = nil
        }
        for i in s.assignments.indices {
            s.assignments[i].title = WidgetPrivacy.clean(s.assignments[i].title)
            s.assignments[i].courseName = WidgetPrivacy.clean(s.assignments[i].courseName)
        }
        for i in s.mails.indices {
            s.mails[i].snippet = ""
            s.mails[i].subject = WidgetPrivacy.clean(s.mails[i].subject)
            // Un nombre que es una dirección no es un nombre.
            s.mails[i].fromName = s.mails[i].fromName.contains("@") && !s.mails[i].fromName.contains(where: \.isWhitespace) ? "" : WidgetPrivacy.clean(s.mails[i].fromName, limit: 60)
            // La dirección solo hace falta para saber si escribe una máquina.
            s.mails[i].fromAddress = MailRule.isAutomatic(s.mails[i].fromAddress) ? "noreply" : ""
        }
        s.events.sort { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
        return s
    }

    /// El tiempo llega hecho: se repasa igual, que lleva títulos de eventos.
    private static func sanitized(_ track: Track<WeatherPiece>) -> Track<WeatherPiece> {
        Track(track.beats.map { beat in
            var value = beat.value
            switch value {
            case .sky(var sky):
                sky.line = WidgetPrivacy.clean(sky.line)
                sky.place = WidgetPrivacy.clean(sky.place)
                value = .sky(sky)
            case .say(var say):
                say.title = WidgetPrivacy.clean(say.title)
                say.detail = say.detail.map { WidgetPrivacy.clean($0) }
                value = .say(say)
            }
            return Beat(from: beat.from, value: value)
        }, until: track.until)
    }

    // MARK: Cuándo cambia algo

    private static func changes(_ s: Snapshot, settings: AppSettings, work: WorkBook, now: Date, until: Date, calendar: Calendar) -> [Date] {
        var found = Set<Date>()
        func add(_ d: Date) { if d > now && d < until { found.insert(d) } }
        for e in s.events where e.response != .declined && e.end > now && e.start.addingTimeInterval(-15 * 60) < until {
            add(e.start.addingTimeInterval(-15 * 60)); add(e.start); add(e.end)
        }
        for a in s.assignments where a.state == .pending {
            guard let due = a.due else { continue }
            add(due.addingTimeInterval(-48 * 3600)); add(due.addingTimeInterval(-BoardMaker.turnInWarning)); add(due); add(due.addingTimeInterval(1))
        }
        for m in s.mails {
            if let quote = MailQuote.find(subject: m.subject, snippet: "", sent: m.date, now: now, calendar: calendar) { add(quote.date) }
        }
        for b in work.reserved { add(b.start); add(b.end) }
        work.snoozed.values.forEach(add)
        var day = calendar.startOfDay(for: now)
        while day < until {
            add(day)
            if settings.quietFrom != settings.quietTo {
                for minute in [settings.quietFrom, settings.quietTo] {
                    if let d = calendar.date(bySettingHour: minute / 60 % 24, minute: minute % 60, second: 0, of: day) { add(d) }
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return found.sorted()
    }

    // MARK: Las piezas

    private static func unknown(_ why: String) -> SayPiece { SayPiece(title: "No lo sé", detail: why) }
    private static let partialCalendar = "No he podido leer todo tu calendario."

    private static func next(_ f: BoardFacts, maker: BoardMaker) -> HourPiece {
        guard let card = maker.next(f), let e = f.events.first(where: { $0.id == card.id }) else {
            if let why = f.calendarProblem { return .say(unknown(why)) }
            return .say(f.calendarWhole ? SayPiece(title: "Nada más en la agenda.") : unknown(partialCalendar))
        }
        let place = BoardText.clipped(BoardFacts.place(e), to: 40)
        let note = f.i.weatherNotes[e.id].flatMap { $0.isEmpty ? nil : SpanishText.sentence($0) }
        let today = card.isNow || f.cal.isDate(e.start, inSameDayAs: f.now)
        return .event(HourEvent(clock: card.clock, title: card.title, place: place.isEmpty ? nil : place, note: note, tone: f.tone(title: e.title),
                                at: card.isNow ? e.end : e.start, isNow: card.isNow,
                                day: today ? nil : SpanishText.capitalized(SpanishText.day(e.start, now: f.now, f.cal))))
    }

    private static func free(_ f: BoardFacts) -> FreePiece {
        guard f.calendarWhole else { return .say(unknown(f.calendarProblem ?? partialCalendar)) }
        let busy = f.busy.filter { $0.end.timeIntervalSince($0.start) < 86400 }
        if var last = busy.filter({ $0.start <= f.now && $0.end > f.now }).max(by: { $0.end < $1.end }) {
            // Lo que empieza antes de que acabe lo anterior tampoco deja hueco.
            for e in busy where e.start <= last.end && e.end > last.end { last = e }
            return .busy(until: last.end, clock: SpanishText.clock(last.end, f.cal), after: BoardText.named(last.title, to: 30))
        }
        if let limit = f.knownLimit { return .free(until: limit.before.start, before: BoardText.named(limit.before.title, to: 30)) }
        // Con algo otro día, hasta cuándo, con las palabras de «Tu día».
        var detail = "No tienes nada más en la agenda."
        if let e = f.upcomingOrDue {
            // Hoy solo queda aquí un plazo de Coursera: basta la hora.
            let days = SpanishText.days(from: f.now, to: e.start, f.cal), time = SpanishText.theClock(e.start, f.cal)
            detail = days == 0 ? "Nada hasta \(time)."
                : "Nada hasta \(SpanishText.longDay(e.start, now: f.now, f.cal))\(days == 1 ? " a \(time)" : "")."
        }
        return .say(SayPiece(title: "Libre", detail: detail, face: .happy))
    }

    private static func dayPiece(_ f: BoardFacts) -> DayPiece {
        if let why = f.calendarProblem { return .say(unknown(why)) }
        let tomorrow = f.dayStart(1)
        let today = f.events.filter {
            !$0.isAllDay && $0.start < tomorrow && ($0.end > f.today || $0.start >= f.today) && $0.end.timeIntervalSince($0.start) < 86400
        }
        if f.calendarWhole, today.allSatisfy({ $0.end <= f.now && $0.start <= f.now }) {
            var until: String?
            if let e = f.upcoming, f.cal.isDate(e.start, inSameDayAs: tomorrow) { until = "Hasta mañana a \(SpanishText.theClock(e.start, f.cal))." }
            return .say(SayPiece(title: today.isEmpty ? "Nada hoy." : "Nada más en la agenda.", detail: until, face: .happy))
        }
        if today.isEmpty { return .say(unknown(partialCalendar)) }
        return .caps(today.map {
            DayCap(clock: SpanishText.clock(max($0.start, f.today), f.cal), title: BoardText.short($0.title), tone: f.tone(title: $0.title), start: $0.start, end: $0.end)
        })
    }

    private static func waiting(_ f: BoardFacts, cards: [WaitingCard], count: Int) -> WaitingPiece {
        guard let card = cards.first else {
            if let why = f.unreadSentence { return .say(unknown(why)) }
            let later = f.i.work.snoozed.values.contains { $0 > f.now }
            return .say(SayPiece(title: later ? "Nadie te espera por ahora." : "Nadie te espera.", face: .happy))
        }
        var person = WaitingPerson(title: card.title, detail: card.detail, button: card.actionTitle, link: .today, more: count - 1)
        if case .reply(let id) = card.action, let mail = f.mail(id) {
            person.link = .reply(key: WidgetLink.key(for: id))
            let name = BoardText.person(mail.fromName)
            if name.isEmpty {
                person.title = BoardText.clipped(BoardText.clean(mail.subject, empty: "Sin asunto"), to: 70)
                person.detail = "Un correo."
                person.short = "Un correo"
            } else {
                if f.quote(mail) == nil { person.detail = "\(name) espera tu respuesta." }
                person.short = "Responder a \(name)"
            }
        } else if card.id.hasPrefix("assignment:"), let a = f.i.snapshot.assignments.first(where: { "assignment:\($0.id)" == card.id }) {
            person.tone = f.tone(courseID: a.courseID)
        }
        return .person(person)
    }

    private static func due(_ f: BoardFacts) -> DuePiece {
        // La que está en marcha, como en la ventana.
        if let a = f.pending.first(where: { $0.id == f.i.work.session?.taskID }) ?? f.pending.first {
            return .task(DueTask(title: BoardText.clean(a.title), tone: f.tone(courseID: a.courseID), due: a.due))
        }
        if let why = f.unreadClassroom { return .say(unknown(why)) }
        if !f.i.snapshot.isRead(.classroom) {
            if case .partial(let why) = f.i.snapshot.statuses[.classroom]?.state { return .say(unknown(BoardText.clean(why, empty: "No he podido leerlo todo."))) }
            return .say(unknown("No he podido leer Classroom."))
        }
        return .say(SayPiece(title: "Sin entregas", detail: "No tienes nada que entregar.", face: .happy))
    }

    private static func mood(_ f: BoardFacts, waiting: Int) -> SayPiece {
        if isQuiet(f), !f.busy.contains(where: { $0.start <= f.now && $0.end > f.now && $0.end.timeIntervalSince($0.start) < 86400 }) {
            return SayPiece(title: "Hasta mañana.", face: .asleep)
        }
        let n = waiting + f.pending.filter { a in a.due.map { $0 < f.now || SpanishText.days(from: f.now, to: $0, f.cal) == 0 } ?? false }.count
        if n > 0 { return SayPiece(title: n == 1 ? "Te espera" : "Te esperan", detail: n == 1 ? "1 cosa" : "\(n) cosas") }
        if f.unreadSentence != nil { return SayPiece(title: "Falta algo", detail: "por leer") }
        return SayPiece(title: "Nada", detail: "pendiente", face: .happy)
    }

    private static func isQuiet(_ f: BoardFacts) -> Bool {
        let from = f.i.settings.quietFrom, to = f.i.settings.quietTo
        let c = f.cal.dateComponents([.hour, .minute], from: f.now)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if from == to { return false }
        return from < to ? m >= from && m < to : m >= from || m < to
    }

    private static func question(_ s: Suggestion) -> QuestionPiece {
        let key: QuestionPiece.Key = switch s.kind {
        case .now: .now
        case .clash: .clash
        case .plan: .plan
        case .course: .course
        case .study: .study
        }
        return QuestionPiece(key: key, text: s.text)
    }

    private static func coursePieces(_ f: BoardFacts) -> [CoursePiece] {
        let dated = f.dated?.id
        // Lo que ya va dentro de un plan vivo y lo que está en pausa, detrás: no se proponen.
        let covered = Set(f.i.settings.courses.filter { f.i.settings.coveringPlan(of: $0) != nil }.map(\.id))
        func rank(_ c: CoursePiece) -> Int { c.done >= c.total ? 4 : covered.contains(c.id) || c.isPaused ? 3 : c.id == dated ? 0 : c.done > 0 ? 1 : 2 }
        /// Del paso que toca con `done` sesiones hechas, solo su título.
        func step(_ c: Course, done: Int) -> String? {
            var c = c
            c.setDone(done, at: .distantPast, byHand: false)
            guard let index = c.planNext?.index else { return nil }
            let title = WidgetPrivacy.clean(c.steps[index].title)
            return title.isEmpty ? nil : BoardText.clipped(BoardText.step(title), to: 60)
        }
        let all = f.i.settings.courses.map { c in
            let total = max(0, c.totalLessons), done = min(total, max(0, c.doneLessons))
            return CoursePiece(id: c.id, name: BoardText.clean(c.name), done: done, total: total, tone: f.tone(course: c.id), isPaused: c.isPaused,
                               isPlan: c.isPlan, next: step(c, done: done), previous: done > 0 ? step(c, done: done - 1) : nil,
                               following: done < total ? step(c, done: done + 1) : nil)
        }
        return all.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    private static let examWords = ["examen", "examenes", "parcial", "control", "prueba", "test", "recuperacion", "oposicion", "selectividad", "ebau", "evau", "pau", "final"]

    static func isExam(_ title: String) -> Bool {
        let folded = BoardText.folded(title)
        return examWords.contains { folded.contains(" \($0) ") }
    }

    private static func datePieces(_ f: BoardFacts, events: [DayEvent]) -> [DatePiece] {
        var found = events.filter { $0.response != .declined && ($0.start >= f.today || $0.end > f.now) && isExam($0.title) }.map {
            DatePiece(key: WidgetLink.key(for: "event:\($0.id)"), title: BoardText.clean($0.title), date: max($0.start, f.today), isExam: true, tone: f.tone(title: $0.title))
        }
        found += f.i.snapshot.assignments.compactMap { a in
            guard a.state == .pending, f.i.work.done[a.id] == nil, let due = a.due, due >= f.today else { return nil }
            return DatePiece(key: WidgetLink.key(for: "assignment:\(a.id)"), title: BoardText.clean(a.title), date: due, isExam: isExam(a.title), tone: f.tone(courseID: a.courseID))
        }
        return Array(found.sorted { ($0.isExam ? 0 : 1, $0.date, $0.key) < ($1.isExam ? 0 : 1, $1.date, $1.key) }.prefix(maximumDates))
    }

    // MARK: La semana

    /// Lo que ocupa cada día. No depende de la hora, así que se calcula una vez por semana.
    /// Las reservas que cuentan son las de ahora.
    private struct WeekLoads: Sendable {
        private struct Slot: Sendable { var start: Date; var end: Date; var tone: Tone }
        private struct Day: Sendable {
            var date: Date
            /// Sin pisarse.
            var merged: [(start: Date, end: Date)]
            var tone: Tone
            var seconds: TimeInterval { merged.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } }
        }
        private var weeks: [Date: [Day]] = [:]

        private static let letters = ["L", "M", "X", "J", "V", "S", "D"]
        private static let names = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]

        private static func monday(_ day: Date, _ cal: Calendar) -> Date {
            cal.date(byAdding: .day, value: -((cal.component(.weekday, from: day) + 5) % 7), to: day) ?? day
        }

        mutating func add(facts f: BoardFacts, day: Date, events: [DayEvent]) {
            let monday = Self.monday(day, f.cal)
            if weeks[monday] == nil { weeks[monday] = build(f, events: events, monday: monday) }
        }

        func piece(_ f: BoardFacts) -> WeekPiece {
            guard f.calendarWhole else { return .say(unknown(f.calendarProblem ?? partialCalendar)) }
            let days = weeks[Self.monday(f.today, f.cal)] ?? []
            let most = days.map(\.seconds).max() ?? 0
            let columns = days.enumerated().map { n, d in
                let minutes = Int(d.seconds / 60)
                return WeekColumn(letter: Self.letters[n], load: most > 0 ? d.seconds / most : 0, tone: d.tone, isPast: d.date < f.today, isToday: d.date == f.today,
                                  spoken: "\(Self.names[n]), \(minutes == 0 ? "nada" : SpanishText.duration(minutes))")
            }
            return .days(title: title(f, days), columns)
        }

        private func build(_ f: BoardFacts, events: [DayEvent], monday: Date) -> [Day] {
            var slots = events.filter { $0.response != .declined && $0.isBusy && !$0.isAllDay && $0.end > $0.start && $0.source != .coursera }
                .map { Slot(start: $0.start, end: $0.end, tone: f.tone(title: $0.title)) }
            slots += f.reserved.map { Slot(start: $0.start, end: $0.end, tone: f.tone(taskID: $0.taskID)) }
            slots.sort { ($0.start, $0.end) < ($1.start, $1.end) }
            return (0..<7).map { n in
                let start = f.dayStart(n, from: monday), end = f.dayStart(n + 1, from: monday)
                var merged: [(start: Date, end: Date)] = []
                var tones: [Tone: TimeInterval] = [:]
                for s in slots where s.start < end && s.end > start {
                    let a = max(s.start, start), b = min(s.end, end)
                    tones[s.tone, default: 0] += b.timeIntervalSince(a)
                    if let last = merged.last, a <= last.end { merged[merged.count - 1].end = max(last.end, b) } else { merged.append((a, b)) }
                }
                let tone = Tone.allCases.filter { tones[$0] != nil }.max { tones[$0]! < tones[$1]! } ?? .veil
                return Day(date: start, merged: merged, tone: tone)
            }
        }

        private func title(_ f: BoardFacts, _ days: [Day]) -> String {
            let left = days.filter { $0.date >= f.today }
            // De hoy solo pesa lo que aún no ha acabado.
            let hours = left.map { d in
                d.date == f.today ? d.merged.filter { $0.end > f.now }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / 3600 : d.seconds / 3600
            }
            guard let most = hours.max(), most > 2, let top = hours.firstIndex(of: most) else { return "Semana tranquila" }
            let mean = hours.reduce(0, +) / Double(hours.count)
            if most >= 4 && most >= 1.4 * mean {
                switch SpanishText.days(from: f.now, to: left[top].date, f.cal) {
                case 0: return "Hoy viene cargado"
                case 1: return "Mañana viene cargado"
                default: return "El \(SpanishText.weekday(left[top].date, f.cal)) viene cargado"
                }
            }
            let total = Int(hours.reduce(0, +).rounded())
            return "\(total == 1 ? "Te queda" : "Te quedan") \(total) h esta semana"
        }
    }
}
