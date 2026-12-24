import Foundation

// Los planes de estudio: cursos con pasos. `doneLessons` dice por dónde va.

extension Course {
    /// «sesión» en un plan, «lección» en lo demás.
    var unit: String { isPlan ? "sesión" : "lección" }
    var units: String { isPlan ? "sesiones" : "lecciones" }

    /// El paso que toca y cuántas sesiones hay antes de él. Nil sin pasos o con todo hecho.
    private var current: (index: Int, first: Int)? {
        let done = max(0, doneLessons)
        var first = 0
        for (n, step) in steps.enumerated() {
            if done < first + step.sessions { return (n, first) }
            first += step.sessions
        }
        return nil
    }

    private func next(_ index: Int, session: String?) -> PlanNext {
        let s = steps[index]
        let deliverable = BoardText.clean(s.deliverable ?? "", empty: "")
        let title = BoardText.clean(s.title)
        return PlanNext(index: index, phase: BoardText.clean(s.phase, empty: ""), section: BoardText.clean(s.section, empty: ""), title: title,
                        short: BoardText.step(title), practice: BoardText.clean(s.practice, empty: ""), session: session,
                        deliverable: deliverable.isEmpty ? nil : deliverable)
    }

    /// Lo que toca de un plan.
    public var planNext: PlanNext? {
        current.map { c in
            let n = steps[c.index].sessions
            return next(c.index, session: n > 1 ? "Sesión \(max(0, doneLessons) - c.first + 1) de \(n)" : nil)
        }
    }

    /// El paso de después.
    public var planAfter: PlanNext? {
        current.flatMap { steps.indices.contains($0.index + 1) ? next($0.index + 1, session: nil) : nil }
    }
}

extension BoardMaker {
    public func plan(_ id: UUID, _ i: BoardInput) -> PlanBoard? {
        guard let c = i.settings.courses.first(where: { $0.id == id }), c.isPlan else { return nil }
        let f = BoardFacts(i)
        let total = c.steps.reduce(0) { $0 + $1.sessions }, done = min(total, max(0, c.doneLessons))
        let today = f.cal.dateComponents([.year, .month, .day], from: f.now)
        let todayNumber = Self.dayNumber(today.year ?? 0, today.month ?? 1, today.day ?? 1)

        var phases: [PlanBoard.Phase] = []
        var sections = 0, first = 0
        var now: Int?, planned: (text: String, day: Int)?
        var last: (phase: String, section: String)?
        for (n, step) in c.steps.enumerated() {
            let mine = min(step.sessions, max(0, done - first))
            let isNow = now == nil && done < first + step.sessions
            let day = step.planned.flatMap { Self.day($0, today: todayNumber) }
            let date = day?.text
            if isNow { (now, planned) = (n, day) }
            let state: PlanBoard.State = isNow ? .now : mine == step.sessions ? .done : mine > 0 ? .partial : .later
            let deliverable = BoardText.clean(step.deliverable ?? "", empty: "")
            let title = BoardText.clean(step.title)
            let row = PlanBoard.Row(id: n, title: title, short: BoardText.step(title), practice: BoardText.clean(step.practice, empty: ""),
                                    state: state, sessions: step.sessions, done: mine, first: first, planned: date,
                                    deliverable: deliverable.isEmpty ? nil : deliverable)
            if last?.phase != step.phase {
                phases.append(PlanBoard.Phase(id: phases.count, title: BoardText.clean(step.phase, empty: ""), sections: []))
                last = nil
            }
            if last?.section != step.section {
                phases[phases.count - 1].sections.append(PlanBoard.Section(id: sections, title: BoardText.clean(step.section, empty: ""), rows: [], sessions: 0, done: 0))
                sections += 1
            }
            last = (step.phase, step.section)
            let p = phases.count - 1, s = phases[p].sections.count - 1
            phases[p].sections[s].rows.append(row)
            phases[p].sections[s].sessions += step.sessions
            phases[p].sections[s].done += mine
            first += step.sessions
        }

        // Cuándo tocaba en el calendario original, sin contar retrasos. Sin empezar no se va por ningún sitio.
        var phrase = coursePhrase(c, f)
        if let planned, let now, !c.isPaused, done > 0 {
            // La fecha de un bloque de varias sesiones es la de su comienzo.
            let when = c.steps[now].sessions > 1 ? "Este bloque estaba previsto desde el \(planned.text)."
                : planned.day < todayNumber ? "Esto tocaba el \(planned.text)."
                : planned.day == todayNumber ? "Esto toca hoy."
                : "Esto está previsto para el \(planned.text)."
            // «Sin fecha» detrás de una fecha parece que la desdice.
            if phrase.hasPrefix("Sin fecha. ") { phrase.removeFirst("Sin fecha. ".count) }
            phrase = "\(when) \(phrase)"
        }
        return PlanBoard(courseID: c.id, name: BoardText.clean(c.name), tone: f.tone(course: c.id), phases: phases, now: now, done: done, total: total,
                         phrase: phrase, isPaused: c.isPaused)
    }

    /// «2026-11-25» como «25 de noviembre», sin partirse, y su número de día. Nil si no es un día que exista.
    /// Sin `Calendar`, que con cientos de pasos pesa.
    static func day(_ s: String, today: Int) -> (text: String, day: Int)? {
        let p = s.split(separator: "-", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard p.count == 3, (1...9999).contains(p[0]), (1...12).contains(p[1]), p[2] >= 1 else { return nil }
        let leap = p[0] % 4 == 0 && (p[0] % 100 != 0 || p[0] % 400 == 0)
        guard p[2] <= [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][p[1] - 1] else { return nil }
        var text = "\(p[2]) de \(SpanishText.monthNames[p[1] - 1])"
        let number = dayNumber(p[0], p[1], p[2])
        // Pasado casi un año, «25 de noviembre» a secas sería otro.
        if abs(number - today) > 300 { text += " de \(p[0])" }
        return (text.replacingOccurrences(of: " ", with: "\u{00A0}"), number)
    }

    /// Días desde un origen fijo: solo sirve para restar dos.
    static func dayNumber(_ year: Int, _ month: Int, _ day: Int) -> Int {
        let y = month > 2 ? year : year - 1, m = month > 2 ? month - 3 : month + 9
        return 365 * y + y / 4 - y / 100 + y / 400 + (153 * m + 2) / 5 + day
    }
}
