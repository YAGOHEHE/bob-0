import Foundation

/// Decide el aviso. Quien lo enseña guarda su `id` en los ya avisados y apunta la hora.
public struct NoticeDecider: NoticeDeciding {
    public init() {}

    public static let reconnectID = "reconnect"

    /// Cambia si el evento cambia de hora, así que sirve para saber si el aviso de salir sigue siendo verdad.
    public static func leaveID(_ e: DayEvent) -> String { "leave:\(e.id):\(Int(e.start.timeIntervalSince1970))" }

    /// Horas de silencio o silenciado. Hay que mirarlo también antes de saludar.
    public func isSilenced(settings: AppSettings, now: Date, calendar: Calendar) -> Bool {
        if let until = settings.mutedUntil, until > now { return true }
        let from = settings.quietFrom, to = settings.quietTo
        let c = calendar.dateComponents([.hour, .minute], from: now)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if from == to { return false }
        return from < to ? m >= from && m < to : m >= from || m < to
    }

    public func next(plan: DayPlan, snapshot: Snapshot, settings: AppSettings, shown: Set<String>, lastShown: Date?, now: Date, calendar: Calendar) -> Notice? {
        guard settings.notchNotices, !isSilenced(settings: settings, now: now, calendar: calendar) else { return nil }
        if let n = leaveSoon(snapshot, shown: shown, now: now, calendar: calendar) { return n }
        // Diez minutos entre avisos; solo "sal ya" se los salta.
        if let last = lastShown, (0..<600).contains(now.timeIntervalSince(last)) { return nil }
        return dueSoon(snapshot, shown: shown, now: now, calendar: calendar)
            ?? reconnect(snapshot, shown: shown, now: now)
            ?? mail(snapshot, shown: shown, now: now, calendar: calendar)
            ?? course(plan, settings: settings, shown: shown, now: now, calendar: calendar)
    }

    private func leaveSoon(_ s: Snapshot, shown: Set<String>, now: Date, calendar: Calendar) -> Notice? {
        // Las fechas de Coursera son orientativas: no hay que salir corriendo por ellas.
        let coming = s.events.filter { e in
            !e.isAllDay && e.isBusy && e.response != .declined && e.source != .coursera && (60...600).contains(e.start.timeIntervalSince(now))
        }.sorted { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }
        for e in coming {
            let id = Self.leaveID(e)
            guard !shown.contains(id) else { continue }
            let minutes = Int((e.start.timeIntervalSince(now) / 60).rounded(.up))
            return Notice(id: id, kind: .leaveSoon, face: .hurry, title: "\(BoardFacts.isOnline(e) ? "Empieza" : "Sal") en \(minutes) \(minutes == 1 ? "minuto" : "minutos")",
                          // En línea el título ya dice «Empieza».
                          detail: "\(SpanishText.capitalized(BoardText.named(e.title)))\(BoardFacts.isOnline(e) ? "," : " empieza") a \(SpanishText.theClock(e.start, calendar)).", side: SpanishText.clock(now, calendar),
                          expires: e.start)
        }
        return nil
    }

    private func dueSoon(_ s: Snapshot, shown: Set<String>, now: Date, calendar: Calendar) -> Notice? {
        let pending = s.assignments.filter { $0.state == .pending && ($0.due ?? .distantPast) > now }
            .sorted { $0.due! != $1.due! ? $0.due! < $1.due! : $0.id < $1.id }
        for a in pending {
            let due = a.due!
            let near = due.timeIntervalSince(now) <= 3 * 3600
            let morning = calendar.isDate(due, inSameDayAs: now) && (8..<14).contains(calendar.component(.hour, from: now))
            guard near || morning else { continue }
            let id = "due:\(a.id):\(stamp(due)):\(near ? "3h" : "morning")"
            guard !shown.contains(id) else { continue }
            // Si Classroom no responde, puede que ya esté entregada: se dice.
            // El nombre va en el detalle: en el título no concordaría con los plurales.
            let title = BoardText.clipped(BoardText.clean(a.title), to: 60), course = BoardText.clipped(BoardText.clean(a.courseName, empty: ""), to: 60)
            let detail = !s.isRead(.classroom) ? "\(title): no he podido comprobar si ya está."
                : SpanishText.sentence(course.isEmpty ? title : "\(title), de \(course)")
            return Notice(id: id, kind: .dueSoon, face: near ? .hurry : .look, title: "Entrega a \(SpanishText.theClock(due, calendar))",
                          detail: detail, side: calendar.isDate(due, inSameDayAs: now) ? "Hoy" : "Mañana",
                          actionTitle: "Ver", action: a.url.map { .openURL($0) } ?? .openWindow, expires: due)
        }
        return nil
    }

    private func reconnect(_ s: Snapshot, shown: Set<String>, now: Date) -> Notice? {
        let broken = Snapshot.readSources.compactMap { s.statuses[$0] }.filter { $0.state == .needsReconnect }
        guard !broken.isEmpty else { return nil }
        // Marca fija: quien enseña los avisos la borra al volver a conectar, y así hay uno por caducidad.
        let id = Self.reconnectID
        guard !shown.contains(id) else { return nil }
        return Notice(id: id, kind: .problem, face: .down, title: "Vuelve a conectar Google", detail: "El permiso de Google ya no vale.",
                      side: "Parado", actionTitle: "Abrir Ajustes", action: .openSettings, expires: now.addingTimeInterval(3600))
    }

    private func mail(_ s: Snapshot, shown: Set<String>, now: Date, calendar: Calendar) -> Notice? {
        // Solo el más reciente. Si ya se avisó, no se va tirando de los anteriores.
        guard let m = MailRule.pending(s.mails, now: now, calendar: calendar).first, now.timeIntervalSince(m.date) < 24 * 3600 else { return nil }
        let id = "mail:\(m.id):\(stamp(m.date))"
        guard !shown.contains(id) else { return nil }
        return Notice(id: id, kind: .mail, face: .look, title: MailRule.sender(m), detail: BoardText.clean(m.subject, empty: "(sin asunto)"),
                      side: "Correo", actionTitle: "Ver", action: m.url.map { .openURL($0) } ?? .openWindow, expires: m.date.addingTimeInterval(24 * 3600))
    }

    private func course(_ plan: DayPlan, settings: AppSettings, shown: Set<String>, now: Date, calendar: Calendar) -> Notice? {
        guard let suggestion = plan.suggestion, suggestion.gap.start <= now,
              let c = settings.courses.first(where: { $0.id == suggestion.courseID }), settings.isProposable(c) else { return nil }
        let expires = suggestion.gap.end.addingTimeInterval(-Double(c.minutesPerLesson) * 60)
        let d = calendar.dateComponents([.year, .month, .day], from: now)
        let id = "course:\(d.year ?? 0)-\(d.month ?? 0)-\(d.day ?? 0)"
        guard !shown.contains(id), now <= expires else { return nil }
        let what = c.planNext?.short ?? BoardText.clipped(BoardText.clean(c.name, empty: "Curso sin nombre"), to: 60)
        return Notice(id: id, kind: .course, face: .look, title: "Te cabe la \(c.unit) \(max(0, c.doneLessons) + 1)",
                      detail: "\(what), unos \(c.minutesPerLesson) min.", side: "Curso", actionTitle: "Ver", action: .openWindow, expires: expires)
    }

    public func greeting(_ g: Greeting, plan: DayPlan, settings: AppSettings, now: Date, calendar: Calendar) -> Notice {
        var title: String
        switch g {
        case .longTime: title = "Cuánto tiempo"
        case .newDay(let h): title = (5..<14).contains(h) ? "Buenos días" : (14..<21).contains(h) ? "Buenas tardes" : "Buenas noches"
        case .sameDay: title = "Hola de nuevo"
        }
        let name = settings.userName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { title += ", \(name)" }
        // Contento solo si se ha leído todo: con fallos, el saludo se queda mirando.
        return Notice(id: "greeting:\(stamp(now))", kind: .greeting, face: isComplete(plan) ? .happy : .look, title: title, detail: greetingDetail(plan, now: now, calendar: calendar),
                      actionTitle: plan.attention.isEmpty ? nil : "Ver", action: .openWindow, expires: now.addingTimeInterval(120))
    }

    /// El detalle del plan solo empieza así cuando falta algo por leer.
    private func isComplete(_ plan: DayPlan) -> Bool {
        plan.pose != .offline && !plan.detail.hasPrefix("No he podido") && plan.detail != SourceStatus.noCalendars
            && plan.detail != "Conecta Google para ver tu día."
    }

    private func greetingDetail(_ plan: DayPlan, now: Date, calendar: Calendar) -> String {
        // Si falta algo por leer, manda la explicación del plan.
        guard isComplete(plan) else { return plan.detail }
        if let only = plan.attention.first, plan.attention.count == 1, only.kind == .mail {
            return SpanishText.sentence("Solo un correo te necesita, el de \(BoardText.named(only.title, to: 40))")
        }
        if !plan.attention.isEmpty { return "\(SpanishText.things(plan.attention.count))." }
        if let next = plan.next, calendar.isDate(next.start, inSameDayAs: now) {
            return "Nada te necesita. Lo siguiente, a \(SpanishText.theClock(next.start, calendar))."
        }
        return "Nada te necesita."
    }

    private func stamp(_ d: Date) -> Int { Int(d.timeIntervalSince1970) }
}
