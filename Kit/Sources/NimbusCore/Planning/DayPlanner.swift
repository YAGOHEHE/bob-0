import Foundation

/// Las reglas del día. Función pura: la hora y el calendario llegan de fuera.
public struct DayPlanner: DayPlanning {
    public init() {}

    private enum Urgency { static let dueToday = 500, overdue = 400, dueSoon = 300, mail = 200, invitation = 100 }

    public func plan(_ s: Snapshot, settings: AppSettings, now: Date, calendar: Calendar) -> DayPlan {
        let day = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
        let live = s.events.filter { $0.response != .declined }.sorted {
            $0.start != $1.start ? $0.start < $1.start : $0.end != $1.end ? $0.end < $1.end : $0.id < $1.id
        }
        // El final es exclusivo: un evento de todo el día de ayer acaba hoy a las 0:00 y no cuenta.
        let today = live.filter { $0.start < tomorrow && ($0.end > day || $0.start >= day) }
        let events = today.filter { !$0.isAllDay }, allDay = today.filter(\.isAllDay)
        let next = live.first { !$0.isAllDay && $0.start > now }
        // Sin Calendar leído no se afirma que haya huecos.
        let gaps = s.hasData(.calendar) ? Self.gaps(events, now: now, calendar: calendar) : []
        let attention = Self.attention(s, events: live, now: now, calendar: calendar)
        let suggestion = Self.suggestion(s, settings: settings, gaps: gaps, now: now, calendar: calendar)

        let pose: DotsPose
        if s.unreadSources.count == Snapshot.readSources.count {
            pose = .offline
        } else if attention.contains(where: { $0.date.map { $0 < tomorrow } ?? false }) {
            pose = .needsYou
        } else {
            pose = .calm
        }

        return DayPlan(day: day, headline: Self.headline(s, count: attention.count),
                       detail: Self.detail(s, events: events, allDay: allDay, needs: attention.count, now: now, calendar: calendar),
                       events: events, allDay: allDay, gaps: gaps, attention: attention, next: next, suggestion: suggestion, pose: pose)
    }

    // MARK: Huecos

    static func gaps(_ events: [DayEvent], now: Date, calendar: Calendar) -> [Gap] {
        guard let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: now),
              let night = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: now) else { return [] }
        var cursor = max(now, morning)
        var found: [Gap] = []
        func add(until end: Date) {
            if end.timeIntervalSince(cursor) >= 30 * 60 { found.append(Gap(start: cursor, end: end)) }
        }
        // Vienen ordenados por comienzo: basta con avanzar el cursor para unir los solapados.
        for e in events where e.isBusy && !e.isAllDay && e.source != .coursera && e.end > cursor && e.start < night {
            add(until: e.start)
            cursor = max(cursor, e.end)
        }
        if cursor < night { add(until: night) }
        return found
    }

    // MARK: Lo que te necesita

    static func attention(_ s: Snapshot, events: [DayEvent], now: Date, calendar: Calendar) -> [AttentionItem] {
        var items: [AttentionItem] = []
        let today = calendar.startOfDay(for: now)
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: today) ?? today.addingTimeInterval(-7 * 86400)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86400)
        for a in s.assignments where a.state == .pending {
            guard let due = a.due else { continue }
            let urgency: Int, verb: String
            if due < now {
                guard due >= weekAgo else { continue }
                (urgency, verb) = (Urgency.overdue, "Venció")
            } else if due < tomorrow {
                (urgency, verb) = (Urgency.dueToday, "Vence")
            } else if due.timeIntervalSince(now) <= 48 * 3600 {
                (urgency, verb) = (Urgency.dueSoon, "Vence")
            } else { continue }
            let days = SpanishText.days(from: now, to: due, calendar)
            let when = days < -1 ? SpanishText.day(due, now: now, calendar) : "\(SpanishText.day(due, now: now, calendar)) a \(SpanishText.theClock(due, calendar))"
            let name = BoardText.clean(a.courseName, empty: ""), course = name.isEmpty ? "" : "\(name) · "
            items.append(AttentionItem(id: "assignment:\(a.id)", kind: .assignment, title: BoardText.clean(a.title), detail: "\(course)\(verb) \(when)", date: due, url: a.url, urgency: urgency))
        }
        for m in MailRule.pending(s.mails, now: now, calendar: calendar) {
            items.append(AttentionItem(id: "mail:\(m.id)", kind: .mail, title: MailRule.sender(m), detail: BoardText.clean(m.subject, empty: "(sin asunto)"), date: m.date, url: m.url, urgency: Urgency.mail))
        }
        var series = Set<String>()
        for e in events where e.response == .needsAction && e.source != .coursera && e.end > now {
            // Una invitación que se repite es una sola cosa por responder.
            let base = e.id.replacingOccurrences(of: #"_\d{8}(T\d{6}Z)?$"#, with: "", options: .regularExpression)
            guard series.insert(e.calendarID + "|" + base).inserted else { continue }
            let when = SpanishText.day(e.start, now: now, calendar) + (e.isAllDay ? "" : " a \(SpanishText.theClock(e.start, calendar))")
            items.append(AttentionItem(id: "event:\(e.id)", kind: .event, title: BoardText.clean(e.title), detail: "Sin responder · \(when)", date: e.start, url: e.url, urgency: Urgency.invitation))
        }
        return items.sorted {
            if $0.urgency != $1.urgency { return $0.urgency > $1.urgency }
            let a = $0.date ?? .distantFuture, b = $1.date ?? .distantFuture
            // El correo, del más nuevo al más viejo; lo demás, por lo que llega antes.
            if a != b { return $0.kind == .mail ? a > b : a < b }
            return $0.id < $1.id
        }
    }

    // MARK: Curso

    static func suggestion(_ s: Snapshot, settings: AppSettings, gaps: [Gap], now: Date, calendar: Calendar) -> CourseSuggestion? {
        // Si no se ha podido leer Classroom, no se sabe si hoy vence algo.
        guard s.hasData(.calendar), s.isRead(.classroom),
              !s.assignments.contains(where: { a in a.state == .pending && a.due.map { calendar.isDate($0, inSameDayAs: now) } == true }),
              let gap = gaps.first, gap.start <= now,
              let course = settings.courses.first(where: { settings.isProposable($0) && $0.minutesPerLesson <= gap.minutes })
        else { return nil }
        return CourseSuggestion(courseID: course.id, gap: gap)
    }

    // MARK: Frases

    static func headline(_ s: Snapshot, count: Int) -> String {
        // A un calendario a medias no le debe nada lo pendiente; a una clase sin leer, sí.
        let complete = s.unreadSources.isEmpty && (s.statuses[.classroom].map { $0.state == .ok } ?? false)
        if count > 0 || complete { return SpanishText.things(count) }
        if Snapshot.readSources.allSatisfy({ (s.statuses[$0]?.state ?? .notConnected) == .notConnected }) { return "Sin conectar" }
        return s.unreadSources.count == Snapshot.readSources.count ? "No he podido leer tu día" : "Me falta algo por leer"
    }

    static func detail(_ s: Snapshot, events: [DayEvent], allDay: [DayEvent], needs: Int, now: Date, calendar: Calendar) -> String {
        let unread = s.unreadSources
        if !unread.isEmpty {
            if unread.allSatisfy({ (s.statuses[$0]?.state ?? .notConnected) == .notConnected }), unread.count == Snapshot.readSources.count {
                return "Conecta Google para ver tu día."
            }
            if unread == [.calendar], s.statuses[.calendar]?.state == .failed(SourceStatus.noCalendars) { return SourceStatus.noCalendars }
            return "No he podido leer \(SpanishText.nor(unread.map(SpanishText.sourceName)))."
        }
        if !s.partialProblems.isEmpty { return s.partialProblems.joined(separator: " ") }
        // Solo cuenta lo que ocupa: lo marcado como disponible no quita que estés libre.
        let busy = events.filter { $0.isBusy && $0.source != .coursera }
        if let current = busy.filter({ $0.start <= now && $0.end > now }).max(by: { $0.end < $1.end }) {
            return calendar.isDate(current.end, inSameDayAs: now)
                ? "Ahora, \(BoardText.named(current.title)) hasta \(SpanishText.theClock(current.end, calendar))."
                : SpanishText.sentence("Ahora, \(BoardText.named(current.title))")
        }
        let wholeDay = allDay.first { $0.isBusy }
        let coming = busy.first { $0.start > now }
        if needs > 0 {
            // Sin nada que ocupe, lo siguiente puede ser algo marcado como disponible: también está en el calendario.
            if let next = coming ?? events.first(where: { $0.start > now }) {
                return "Luego, \(BoardText.named(next.title)) a \(SpanishText.theClock(next.start, calendar))."
            }
        }
        if let wholeDay { return SpanishText.sentence("Hoy, \(BoardText.named(wholeDay.title)), todo el día") }
        if needs > 0 { return "Hoy no tienes nada más en el calendario." }
        if let coming { return "Libre hasta \(SpanishText.theClock(coming.start, calendar))." }
        return "Libre el resto del día."
    }
}
