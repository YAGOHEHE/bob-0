import Foundation

extension BoardMaker {
    private static let quarter: TimeInterval = 900

    private static func nextQuarter(_ d: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (d.timeIntervalSinceReferenceDate / quarter).rounded(.up) * quarter)
    }

    /// Cada tarea sin rato, en un hueco de 9:00 a 21:00 antes de su plazo. No reserva nada.
    public func plan(_ i: BoardInput) -> WeekPlan {
        let f = BoardFacts(i)
        // Sin Calendar leído no se sabe qué hay: no se propone nada.
        guard f.calendarRead else { return WeekPlan() }
        var busy: [(start: Date, end: Date)] = f.events.filter { $0.isBusy && !$0.isAllDay }.map { ($0.start, $0.end) }
        busy += f.reserved.map { ($0.start, $0.end) }
        busy += f.waitingMails.compactMap { m in f.quote(m).map { ($0.date, $0.end) } }
        if let s = i.work.session, s.secondsLeft(now: i.now) > 0 { busy.append((i.now, i.now.addingTimeInterval(Double(s.secondsLeft(now: i.now))))) }
        var used = Set(f.reserved.filter { $0.end > i.now }.map { f.cal.startOfDay(for: $0.start) })

        var result = WeekPlan()
        let tasks = f.pending.filter { f.reservation($0.id) == nil && $0.due.map { $0 > i.now } != false }
            .sorted { ($0.due ?? .distantFuture, $0.id) < ($1.due ?? .distantFuture, $1.id) }
        // Lo que no tiene fecha solo completa: con muchos materiales sueltos, la semana se llenaría de ratos que nadie ha pedido.
        let dated = tasks.filter { $0.due != nil }, loose = tasks.filter { $0.due == nil }
        for a in dated + loose.prefix(max(0, 3 - dated.count)) {
            let title = BoardText.clean(a.title)
            let seconds = i.work.left[a.id].flatMap { $0 > 0 ? $0 : nil } ?? i.work.minutes[a.id].flatMap { $0 > 0 ? $0 * 60 : nil } ?? 3600
            let length = max(1, (Double(seconds) / Self.quarter).rounded(.up)) * Self.quarter
            // Sin fecha, en la próxima semana.
            let deadline = a.due ?? f.dayStart(8)
            // Más allá de lo leído no se sabe qué hay.
            let last = min(SpanishText.days(from: i.now, to: f.horizon, f.cal) - 1, max(0, SpanishText.days(from: i.now, to: deadline, f.cal)))
            let days = (0...max(0, last)).map { f.dayStart($0) }

            func slot(on day: Date, margin: TimeInterval) -> Date? {
                guard let open = f.cal.date(bySettingHour: 9, minute: 0, second: 0, of: day),
                      let close = f.cal.date(bySettingHour: 21, minute: 0, second: 0, of: day) else { return nil }
                let limit = min(close, deadline)
                var cursor = max(open, Self.nextQuarter(i.now))
                for b in busy.sorted(by: { $0.start < $1.start }) where b.end.addingTimeInterval(margin) > cursor && b.start < limit {
                    if cursor.addingTimeInterval(length) <= b.start { break }
                    cursor = max(cursor, Self.nextQuarter(b.end.addingTimeInterval(margin)))
                }
                return cursor.addingTimeInterval(length) <= limit ? cursor : nil
            }
            // Primero con aire después de lo que hay y sin dos el mismo día; si no, como quepa.
            var start: Date?
            for (margin, spread) in [(1800.0, true), (1800, false), (0, true), (0, false)] where start == nil {
                for day in days where start == nil && !(spread && used.contains(day)) { start = slot(on: day, margin: margin) }
            }
            guard let start else { result.unplaced.append(title); continue }
            let end = start.addingTimeInterval(length)
            busy.append((start, end))
            used.insert(f.cal.startOfDay(for: start))
            result.blocks.append(WorkBlock(id: "p-\(a.id)", taskID: a.id, title: title, start: start, end: end))
        }
        result.blocks.sort { ($0.start, $0.id) < ($1.start, $1.id) }
        return result
    }

    public func stillFits(_ plan: WeekPlan, _ i: BoardInput) -> Bool {
        let f = BoardFacts(i)
        let busy = f.busy.map { ($0.start, $0.end) } + f.waitingMails.compactMap { m in f.quote(m).map { ($0.date, $0.end) } }
        return plan.blocks.allSatisfy { b in
            // Sin Classroom leído, que la tarea no esté no significa nada.
            let task = f.pending.first { $0.id == b.taskID }
            guard task != nil || !i.snapshot.hasData(.classroom), i.work.done[b.taskID] == nil else { return false }
            guard b.start >= i.now, task?.due.map({ b.end <= $0 }) ?? true else { return false }
            return !busy.contains { $0.0 < b.end && $0.1 > b.start } && !f.reserved.contains { $0.taskID != b.taskID && $0.start < b.end && $0.end > b.start }
        }
    }
}

extension BoardMaker {
    /// Lo que se dice cuando «Planificar» no propone nada. Sin haber leído, «no hay nada» sería inventarlo.
    public static func noPlan(_ plan: WeekPlan, _ i: BoardInput) -> String {
        let f = BoardFacts(i)
        if let why = f.calendarProblem { return why }
        if !plan.unplaced.isEmpty { return "No he encontrado hueco antes de los plazos." }
        if !i.snapshot.hasData(.classroom) { return "No he podido leer Classroom." }
        return i.snapshot.isRead(.classroom) ? f.unreadClassroom ?? "No hay nada que planificar." : "No veo entregas que planificar."
    }
}
