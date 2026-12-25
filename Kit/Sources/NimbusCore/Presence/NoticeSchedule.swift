import Foundation

/// Un aviso puesto de antemano, para donde la app no puede estar mirando (iPad).
public struct ScheduledNotice: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case leave, due, course, expiry }
    /// El mismo hecho a la misma hora da siempre el mismo id.
    public var id: String
    public var kind: Kind
    public var title: String
    public var body: String
    public var fireAt: Date
    /// Desde cuándo lo que dice deja de ser verdad.
    public var until: Date
    /// A dónde lleva al tocarlo.
    public var link: WidgetLink
}

/// Qué avisos salen y cuándo, a partir de lo último leído. Función pura. Sin asuntos ni nombres de correo.
public enum NoticeSchedule {
    /// iPadOS guarda 64 y, pasados de ahí, se queda con los últimos añadidos y no con los más cercanos.
    public static let limit = 60
    public static let horizonDays = 7

    /// `delivered`: los que ya han sonado, para no repetirlos. `expires`: cuándo caduca la app, si se sabe.
    public static func make(snapshot: Snapshot?, settings: AppSettings, work: WorkBook = WorkBook(), expires: Date? = nil,
                            delivered: Set<String> = [], now: Date, calendar: Calendar) -> [ScheduledNotice] {
        guard let end = calendar.date(byAdding: .day, value: horizonDays, to: now) else { return [] }
        var seen = delivered
        func ahead(_ found: [ScheduledNotice]) -> [ScheduledNotice] {
            found.filter { $0.fireAt > now && $0.fireAt <= end }
                .sorted { $0.fireAt != $1.fireAt ? $0.fireAt < $1.fireAt : $0.id < $1.id }
                .filter { seen.insert($0.id).inserted }
        }
        let quiet = Quiet(settings: settings, calendar: calendar)
        // El de caducar no se queda fuera por muchos que haya: sin él, la app deja de abrirse sin avisar.
        let ending = ahead(expires.map { expiry($0, quiet: quiet, calendar: calendar) } ?? [])
        var found: [ScheduledNotice] = []
        if let s = snapshot, !s.isSample {
            found = leave(s, quiet: quiet, calendar: calendar) + due(s, work: work, quiet: quiet, now: now, calendar: calendar)
            // Solo el primero dice por cuál se va: los de otros días se ponen sin saber si para entonces se habrá hecho.
            let studies = courses(s, settings: settings, work: work, quiet: quiet, now: now, calendar: calendar)
                .filter { $0.numbered.fireAt > now && !delivered.contains($0.numbered.id) }
            found += studies.prefix(1).map(\.numbered) + studies.dropFirst().map(\.plain)
        }
        return (ahead(found).prefix(limit - ending.count) + ending).sorted { $0.fireAt != $1.fireAt ? $0.fireAt < $1.fireAt : $0.id < $1.id }
    }

    /// De los que han sonado y siguen a la vista, los que ya no son verdad: pasados, hechos, cambiados o de una caducidad vieja.
    public static func outdated(_ shown: [(id: String, title: String)], snapshot: Snapshot?, settings: AppSettings, work: WorkBook = WorkBook(),
                                expires: Date? = nil, now: Date, calendar: Calendar) -> [String] {
        let quiet = Quiet(settings: settings, calendar: calendar)
        var found = expires.map { expiry($0, quiet: quiet, calendar: calendar) } ?? []
        if let s = snapshot, !s.isSample {
            found += leave(s, quiet: quiet, calendar: calendar) + due(s, work: work, quiet: quiet, now: now, calendar: calendar)
            found += courses(s, settings: settings, work: work, quiet: quiet, now: now, calendar: calendar).flatMap { [$0.numbered, $0.plain] }
        }
        let standing = Set(found.filter { $0.until > now }.map { [$0.id, $0.title] })
        return shown.filter { !standing.contains([$0.id, $0.title]) }.map(\.id)
    }

    // MARK: Silencio

    struct Quiet {
        var settings: AppSettings
        var calendar: Calendar

        func covers(_ d: Date) -> Bool { NoticeDecider().isSilenced(settings: settings, now: d, calendar: calendar) }

        /// La misma hora o, si cae en silencio, cuando este acaba.
        func after(_ d: Date) -> Date {
            var at = d
            if let muted = settings.mutedUntil, muted > at { at = muted }
            guard covers(at) else { return at }
            let to = DateComponents(hour: settings.quietTo / 60, minute: settings.quietTo % 60)
            return calendar.nextDate(after: at, matching: to, matchingPolicy: .nextTime) ?? at
        }
    }

    // MARK: Salir

    private static func leave(_ s: Snapshot, quiet: Quiet, calendar: Calendar) -> [ScheduledNotice] {
        s.events.compactMap { e in
            guard !e.isAllDay, e.isBusy, e.response != .declined, e.source != .coursera else { return nil }
            let at = e.start.addingTimeInterval(-600)
            // Este no se corre: después de la hora ya no sirve.
            guard !quiet.covers(at) else { return nil }
            let online = BoardFacts.isOnline(e)
            let name = SpanishText.capitalized(BoardText.named(e.title)), clock = SpanishText.theClock(e.start, calendar)
            var body = online ? "\(name), a \(clock)." : "\(name) empieza a \(clock)"
            if !online {
                let place = BoardText.clean(e.location ?? "", empty: "")
                if place.isEmpty || place.contains("://") { body += "." }
                else if place.lowercased().hasPrefix("aula ") { body += " en el aula \(BoardText.clipped(String(place.dropFirst(5)), to: 30))." }
                else { body += ". " + SpanishText.sentence(BoardText.clipped(place, to: 40)) }
            }
            return ScheduledNotice(id: NoticeDecider.leaveID(e), kind: .leave, title: "\(online ? "Empieza" : "Sal") en 10 minutos",
                                   body: body, fireAt: at, until: e.start, link: .today)
        }
    }

    // MARK: Entregas

    /// Pendiente en Classroom y sin marcar aquí como hecha ni como «Ya está».
    private static func isOpen(_ a: Assignment, _ work: WorkBook) -> Bool {
        a.state == .pending && work.done[a.id] == nil && work.handled["assignment:\(a.id)"] == nil && work.handled[a.id] == nil
    }

    private static func due(_ s: Snapshot, work: WorkBook, quiet: Quiet, now: Date, calendar: Calendar) -> [ScheduledNotice] {
        s.assignments.flatMap { a -> [ScheduledNotice] in
            guard isOpen(a, work), let due = a.due, due > now else { return [] }
            let title = BoardText.clipped(BoardText.clean(a.title), to: 60), course = BoardText.clipped(BoardText.clean(a.courseName, empty: ""), to: 60)
            func notice(_ tag: String, _ at: Date) -> ScheduledNotice? {
                let at = quiet.after(at)
                // Corrido por el silencio, puede haberse quedado sin margen.
                guard due.timeIntervalSince(at) >= 1800 else { return nil }
                let today = calendar.isDate(at, inSameDayAs: due)
                // Se pone con días de antelación: cuando suene puede que ya esté en Classroom y aquí no se sepa.
                return ScheduledNotice(id: "due:\(a.id):\(Int(due.timeIntervalSince1970)):\(tag)", kind: .due,
                                       title: "Entrega \(today ? "" : "mañana ")a \(SpanishText.theClock(due, calendar))",
                                       body: SpanishText.sentence(course.isEmpty ? title : "\(title), de \(course)") + " Si ya está entregada, nada.",
                                       fireAt: at, until: today ? due : calendar.startOfDay(for: due), link: .today)
            }
            let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: due).flatMap { notice("morning", $0) }
            let near = notice("3h", due.addingTimeInterval(-3 * 3600))
            // Con menos de una hora entre los dos, basta uno.
            if let morning, let near, near.fireAt.timeIntervalSince(morning.fireAt) < 3600 { return [near] }
            return [morning, near].compactMap { $0 }
        }
    }

    // MARK: Curso

    /// Uno por día, en orden, con sus dos formas de decirlo: «la lección 13» o «una lección».
    private static func courses(_ s: Snapshot, settings: AppSettings, work: WorkBook, quiet: Quiet, now: Date,
                                calendar: Calendar) -> [(numbered: ScheduledNotice, plain: ScheduledNotice)] {
        // Como la propuesta del día: sin Calendar y Classroom leídos no se afirma que quepa.
        guard s.hasData(.calendar), s.isRead(.classroom) else { return [] }
        let events = (s.events.filter { $0.response != .declined }
            + work.reserved.map { DayEvent(id: $0.id, title: $0.title, start: $0.start, end: $0.end) })
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }
        var found: [(numbered: ScheduledNotice, plain: ScheduledNotice)] = []
        for offset in 0...horizonDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                  let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day) else { continue }
            let d = calendar.dateComponents([.year, .month, .day], from: day)
            let id = "course:\(d.year ?? 0)-\(d.month ?? 0)-\(d.day ?? 0)"
            guard !s.assignments.contains(where: { a in isOpen(a, work) && a.due.map { calendar.isDate($0, inSameDayAs: day) } == true }) else { continue }
            // Los huecos se cuentan desde la mañana, también hoy: si el primero ya ha pasado, hoy no hay aviso.
            let gaps = DayPlanner.gaps(events.filter { calendar.isDate($0.start, inSameDayAs: day) || ($0.start < day && $0.end > day) }, now: morning, calendar: calendar)
            guard let (course, gap) = gaps.lazy.compactMap({ gap -> (Course, Gap)? in
                settings.courses.first { settings.isProposable($0) && $0.minutesPerLesson <= gap.minutes }.map { ($0, gap) }
            }).first else { continue }
            let at = quiet.after(gap.start)
            // Después de esto ya no cabe.
            let last = gap.end.addingTimeInterval(-Double(course.minutesPerLesson) * 60)
            guard at <= last else { continue }
            func notice(_ title: String, _ what: String) -> ScheduledNotice {
                ScheduledNotice(id: id, kind: .course, title: title, body: "\(what), unos \(course.minutesPerLesson) min.", fireAt: at, until: last, link: .course(course.id))
            }
            let name = BoardText.clipped(BoardText.clean(course.name, empty: "Curso sin nombre"), to: 60)
            found.append((notice("Te cabe la \(course.unit) \(max(0, course.doneLessons) + 1)", course.planNext?.short ?? name), notice("Te cabe una \(course.unit)", name)))
        }
        return found
    }

    // MARK: Caducidad

    private static func expiry(_ expires: Date, quiet: Quiet, calendar: Calendar) -> [ScheduledNotice] {
        let found = [2, 1].compactMap { days -> ScheduledNotice? in
            guard let day = calendar.date(byAdding: .day, value: -days, to: expires),
                  let seven = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: day) else { return nil }
            let at = quiet.after(seven)
            guard at < expires else { return nil }
            // Corrido por el silencio puede sonar otro día: manda el que sea al sonar.
            let when = switch SpanishText.days(from: at, to: expires, calendar) { case 0: "hoy"; case 1: "mañana"; default: "pasado mañana" }
            let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: at)) ?? expires
            return ScheduledNotice(id: "expiry:\(Int(expires.timeIntervalSince1970)):\(days)", kind: .expiry, title: "\(AppName.text) caduca \(when)",
                                   body: "Si ya lo has renovado, ábrelo una vez.", fireAt: at, until: min(midnight, expires), link: .window)
        }
        // Los dos al acabar el mismo silencio: basta el último.
        return found.count == 2 && found[0].fireAt == found[1].fireAt ? [found[1]] : found
    }
}
