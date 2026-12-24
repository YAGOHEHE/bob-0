import Foundation

extension BoardMaker {
    public func courses(_ i: BoardInput) -> [CourseCard] {
        let f = BoardFacts(i)
        return i.settings.courses.map { c in
            let total = max(0, c.totalLessons), done = min(total, max(0, c.doneLessons))
            let next = c.planNext
            // En un plan vivo, la tarjeta dice lo que toca; el ritmo se ve al abrirlo.
            let phrase = next.flatMap { c.isPaused ? nil : "Toca: \($0.short)" } ?? coursePhrase(c, f)
            return CourseCard(id: c.id, name: BoardText.clean(c.name), done: done, total: total, progress: c.progress, tone: f.tone(course: c.id),
                              phrase: phrase, isPaused: c.isPaused, isFinished: total > 0 && done == total, isPlan: c.isPlan, next: next,
                              partOf: i.settings.coveringPlan(of: c).map { BoardText.clean($0.name) })
        }
    }

    func coursePhrase(_ c: Course, _ f: BoardFacts) -> String {
        let total = max(0, c.totalLessons), done = min(total, max(0, c.doneLessons)), left = total - done
        if total == 0 { return "Sin \(c.units)." }
        if left == 0 { return "Terminado." }
        // La duración no se parte en dos renglones.
        let time = c.minutesPerLesson > 0 ? SpanishText.duration(left * c.minutesPerLesson).replacingOccurrences(of: " ", with: "\u{00A0}") : nil
        let rest = time.map { "Quedan \($0)." } ?? (left == 1 ? "Queda una \(c.unit)." : "Quedan \(left) \(c.units).")
        if c.isPaused { return left == 1 ? "En pausa. Queda una \(c.unit)." : "En pausa. \(rest)" }
        if left == 1 { return "Solo queda una \(c.unit)." }
        if let pace = pace(c, f) { return pace }
        if done > 0 { return "Sin fecha. \(rest)" }
        return time.map { "Sin empezar. Son\u{00A0}\($0)\u{00A0}en\u{00A0}total." } ?? "Sin empezar. Son \(total) \(c.units)."
    }

    /// Cuántas a la semana hacen falta para llegar a la fecha del curso. Nil sin fecha.
    func pace(_ c: Course, _ f: BoardFacts) -> String? {
        let left = max(0, c.totalLessons - max(0, c.doneLessons))
        guard let date = c.suggestedDate, left > 0 else { return nil }
        var day = SpanishText.dayMonth(date, f.cal).replacingOccurrences(of: " ", with: "\u{00A0}")
        let days = SpanishText.days(from: f.now, to: date, f.cal)
        // Pasado casi un año, «30 de noviembre» a secas sería otro.
        if abs(days) > 300 { day += " de \(f.cal.component(.year, from: date))" }
        let remaining = left == 1 ? "Queda una \(c.unit)." : "Quedan \(left) \(c.units)."
        if days < 0 { return "La fecha era el \(day). \(remaining)" }
        if days == 0 { return "Es para hoy. \(remaining)" }
        // A menos de una semana, «a la semana» no dice nada: por día y con lo que queda.
        if days < 7 {
            if left == 1 { return "Queda una, para el \(day)." }
            if left < days { return "Te quedan \(left) hasta el \(day): menos de una al día." }
            let each = (left + days - 1) / days
            return "Te quedan \(left): \(each == 1 ? "una" : "unas \(SpanishText.count(each))") al día hasta el \(day)."
        }
        let n = (left * 7 + days - 1) / days
        return "Con \(SpanishText.count(n)) a la semana llegas al \(day)."
    }
}
