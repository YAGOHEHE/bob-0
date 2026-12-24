import Foundation

/// Dos cosas que se pisan, o lo que pide un correo encima de algo.
struct Clash {
    var day: Date
    /// La hora en que se pisan.
    var at: Date
    var first: DayEvent
    var second: DayEvent?
    var mail: MailItem?
}

extension BoardMaker {
    /// Primero lo que espera respuesta: un correo, luego una invitación y al final dos cosas tuyas.
    /// `firstOnly`: basta con el que iría delante, que es lo único que mira una pregunta.
    func clashes(_ f: BoardFacts, firstOnly: Bool = false) -> [Clash] {
        guard f.calendarRead else { return [] }
        let horizon = f.dayStart(14)
        var found: [(rank: Int, clash: Clash)] = []
        for m in f.waitingMails {
            guard let q = f.quote(m), q.date < horizon, let other = f.busy.first(where: { $0.start < q.end && $0.end > q.date }) else { continue }
            found.append((0, Clash(day: f.cal.startOfDay(for: q.date), at: q.date, first: other, mail: m)))
        }
        var best: (Int, Date)? = found.map { ($0.rank, $0.clash.at) }.min { $0 < $1 }
        if firstOnly, best != nil { return Array(found.sorted { ($0.rank, $0.clash.at) < ($1.rank, $1.clash.at) }.prefix(1)).map(\.clash) }
        let coming = f.busy.filter { $0.end > f.now && $0.start < horizon && $0.end.timeIntervalSince($0.start) < 86400 }
        for (n, a) in coming.enumerated() {
            // Van por comienzo: en cuanto uno empieza después de que acabe `a`, los demás también.
            for b in coming.dropFirst(n + 1).prefix(while: { $0.start < a.end }) where a.title != b.title {
                let asks = a.response == .needsAction || b.response == .needsAction
                // Comparar los nombres sin acentos es lo caro: solo si este podría ir delante.
                if firstOnly, let best, (asks ? 1 : 2, b.start) >= best { continue }
                if BoardText.folded(a.title) == BoardText.folded(b.title) { continue }
                best = (asks ? 1 : 2, b.start)
                found.append((asks ? 1 : 2, Clash(day: f.cal.startOfDay(for: max(b.start, f.now)), at: b.start, first: a, second: b)))
            }
        }
        return found.sorted { ($0.rank, $0.clash.at) < ($1.rank, $1.clash.at) }.map(\.clash)
    }

    /// «lo de hoy», «lo del jueves».
    private func ofDay(_ day: Date, _ f: BoardFacts) -> String {
        let name = SpanishText.longDay(day, now: f.now, f.cal)
        return name.hasPrefix("el ") ? "del " + name.dropFirst(3) : "de " + name
    }

    public func suggestions(_ i: BoardInput) -> [Suggestion] { suggestions(BoardFacts(i)) }

    func suggestions(_ f: BoardFacts) -> [Suggestion] {
        var list = [Suggestion(kind: .now, text: "¿Qué hago ahora?", tone: task(f)?.tone ?? .cream)]
        if let c = clashes(f, firstOnly: true).first {
            let tone: Tone = c.mail != nil || c.second?.response == .needsAction || c.first.response == .needsAction ? .pink : f.tone(title: c.first.title)
            list.append(Suggestion(kind: .clash(day: c.day), text: "¿Qué hago con lo \(ofDay(c.day, f))?", tone: tone))
        }
        let plans = f.i.settings.courses.filter { $0.isPlan && f.i.settings.isProposable($0) }
        if let c = plans.first(where: { $0.id == f.dated?.id }) ?? plans.first {
            list.append(Suggestion(kind: .study(c.id), text: "¿Qué toca estudiar?", tone: f.tone(course: c.id)))
        }
        list.append(Suggestion(kind: .plan, text: "Planifícame la semana", tone: .veil))
        // En el montón caben cuatro: con un choque y un plan, sobra la del curso.
        if list.count < 4, let c = f.dated ?? f.i.settings.courses.first(where: f.i.settings.isProposable) {
            list.append(Suggestion(kind: .course(c.id), text: "¿Cuánto me falta de \(courseName(c, f))?", tone: f.tone(course: c.id)))
        }
        return list
    }

    public func answer(_ kind: Suggestion.Kind, _ i: BoardInput) -> LocalAnswer {
        let f = BoardFacts(i)
        switch kind {
        case .now: return answerNow(f)
        case .clash(let day): return answerClash(day, f)
        case .plan: return answerPlan(f)
        case .course(let id): return answerCourse(id, f)
        case .study(let id): return answerStudy(id, f)
        }
    }

    private typealias Button = LocalAnswer.Button

    private func nextStones(_ f: BoardFacts) -> [Stone] {
        guard let n = next(f) else { return [] }
        return [Stone(top: n.clock, bottom: BoardText.short(n.title), tone: f.tone(title: n.title))]
    }
    private func showWeek(_ day: Date, _ f: BoardFacts) -> Button {
        let n = SpanishText.days(from: f.now, to: day, f.cal)
        let title = n == 0 ? "Ver hoy" : n == 1 ? "Ver mañana" : (2...6).contains(n) ? "Ver el \(SpanishText.weekday(day, f.cal))" : "Ver la semana"
        return Button(title: title, action: .showWeek(day))
    }

    private func answerNow(_ f: BoardFacts) -> LocalAnswer {
        var stones = nextStones(f)
        let mails = f.waitingMails
        if let m = mails.first, !BoardText.person(m.fromName).isEmpty {
            stones.append(Stone(top: BoardText.person(m.fromName), bottom: "pregunta", tone: .pink))
        }
        guard let t = task(f) else {
            if let m = mails.first {
                let person = BoardText.person(m.fromName)
                let detail = f.quote(m).map { "Pregunta por \(SpanishText.longDay($0.date, now: f.now, f.cal)) a \(SpanishText.theClock($0.date, f.cal))." }
                    ?? SpanishText.sentence(BoardText.clipped(BoardText.clean(m.subject, empty: "Sin asunto"), to: 70))
                return LocalAnswer(text: person.isEmpty ? "Contesta el correo." : "Contesta a \(SpanishText.sentence(person))", detail: detail, stones: stones,
                                   buttons: [Button(title: "Responder", action: .reply(mailID: m.id, at: nil))])
            }
            if let card = waitingCards(f).first {
                return LocalAnswer(text: SpanishText.sentence(card.title), detail: card.detail, stones: nextStones(f), buttons: [showWeek(f.today, f)])
            }
            if let why = f.unreadSentence {
                return LocalAnswer(text: why, detail: "Así que no sé qué queda pendiente.", stones: nextStones(f))
            }
            var detail = f.nothingLeft
            if let n = next(f), !n.isNow, let e = f.upcoming, e.id == n.id, f.cal.isDate(e.start, inSameDayAs: f.now) {
                detail += " \(SpanishText.capitalized(BoardText.named(n.title))) empieza a \(SpanishText.theClock(e.start, f.cal))."
            }
            return LocalAnswer(text: "Descansa.", detail: detail, stones: nextStones(f), buttons: [Button(title: "Volver a Hoy", action: .none)])
        }

        let assignment = f.i.snapshot.assignments.first { $0.id == t.id }
        let name = BoardText.named(assignment == nil ? t.title : BoardText.spokenShort(t.title))
        let needed = (t.startSeconds + 59) / 60
        if t.isRunning {
            let detail = needed == 0 ? "Se ha acabado el tiempo." : "\(needed == 1 ? "Te queda" : "Te quedan") \(SpanishText.duration(needed))."
            return LocalAnswer(text: "Sigue con \(SpanishText.sentence(name))", detail: detail, stones: stones,
                               buttons: [Button(title: "Volver a la tarea", action: .none)])
        }
        let free = f.freeMinutes
        let fits: String?
        if t.minutes != nil || f.i.work.left[t.id] != nil {
            if let free, free.minutes >= needed { fits = "te da tiempo antes de \(BoardText.named(free.before.title))" }
            else { fits = "\(needed < (t.minutes ?? 0) ? "te quedan" : "lleva") \(SpanishText.duration(needed))" }
        } else {
            fits = free.flatMap { $0.minutes >= 15 ? "tienes \(SpanishText.duration($0.minutes)) antes de \(BoardText.named($0.before.title))" : nil }
        }
        var detail: String
        if let a = assignment {
            let subject = SpanishText.capitalized(BoardText.spoken(BoardText.shortWork(a.title).hasPrefix("Tema ") ? BoardText.shortWork(a.title) : BoardText.named(t.title)))
            let many = ["Los ", "Las "].contains { subject.hasPrefix($0) }
            if let due = a.due {
                let day = SpanishText.longDay(due, now: f.now, f.cal)
                if due >= f.now { detail = "\(subject) se \(many ? "entregan" : "entrega") \(day)" }
                else { detail = "\(subject) \(many ? "vencieron" : "venció") \(day)" }
            } else {
                detail = "\(subject) no \(many ? "tienen" : "tiene") fecha"
            }
            if let fits { detail += " y \(fits)" }
        } else {
            detail = t.lines.first.map { String($0.dropLast()) } ?? t.title
            if let fits { detail += " y \(fits)" }
        }
        return LocalAnswer(text: "¿Empezamos con \(name.hasSuffix("?") ? name : name + "?")", detail: SpanishText.sentence(detail), stones: stones,
                           buttons: [Button(title: "Empezar", action: .startTask(t.id)), Button(title: "Luego", action: .none)])
    }

    private func answerClash(_ day: Date, _ f: BoardFacts) -> LocalAnswer {
        let start = f.cal.startOfDay(for: day)
        if let why = f.calendarProblem { return LocalAnswer(text: why, detail: "No sé si ese día se pisa algo.") }
        let dayName = SpanishText.capitalized(SpanishText.longDay(start, now: f.now, f.cal))
        guard let c = clashes(f).first(where: { $0.day == start }) else {
            guard f.calendarWhole else { return LocalAnswer(text: "No he podido leer todo tu calendario.", detail: "No sé si ese día se pisa algo.", buttons: [showWeek(start, f)]) }
            return LocalAnswer(text: "\(dayName) ya no choca.", buttons: [showWeek(start, f)])
        }
        let title = BoardText.clean(c.first.title)
        let firstStone = Stone(top: SpanishText.clock(c.first.start, f.cal), bottom: BoardText.short(title), tone: f.tone(title: title))
        if let m = c.mail {
            let person = BoardText.person(m.fromName)
            let who = person.isEmpty ? "quien escribe" : person
            let asked = Stone(top: SpanishText.clock(c.at, f.cal), bottom: person.isEmpty ? "Correo" : person, tone: .pink)
            let options = reply(to: m.id, f.i)?.options ?? []
            if let propose = options.first, let at = propose.at, at != c.at {
                return LocalAnswer(text: "Proponle \(SpanishText.theClock(at, f.cal)) a \(SpanishText.sentence(who))",
                                   detail: "Es cuando acaba \(SpanishText.sentence(BoardText.spoken(BoardText.named(title))))", stones: [firstStone, asked],
                                   buttons: [Button(title: "Responder", action: .reply(mailID: m.id, at: at)),
                                             Button(title: "Mejor a \(SpanishText.theClock(c.at, f.cal))", action: .reply(mailID: m.id, at: c.at))])
            }
            return LocalAnswer(text: "A \(SpanishText.theClock(c.at, f.cal)) tienes \(SpanishText.sentence(SpanishText.uncapitalizedIfNoun(BoardText.named(title))))",
                               detail: "\(SpanishText.capitalized(who)) te pide esa misma hora.", stones: [firstStone, asked],
                               buttons: [Button(title: person.isEmpty ? "Responder" : "Responder a \(person)", action: .reply(mailID: m.id, at: nil))])
        }
        let second = c.second ?? c.first
        let other = BoardText.clean(second.title)
        var detail = "\(SpanishText.capitalized(SpanishText.and([BoardText.named(title), BoardText.named(other)]))) coinciden a \(SpanishText.theClock(c.at, f.cal))."
        if [c.first, second].contains(where: { $0.response == .needsAction }) { detail += " La invitación se responde en Google Calendar." }
        return LocalAnswer(text: "\(dayName) se pisan dos cosas.", detail: detail,
                           stones: [firstStone, Stone(top: SpanishText.clock(second.start, f.cal), bottom: BoardText.short(other), tone: f.tone(title: other))],
                           buttons: [showWeek(start, f)])
    }

    private func answerPlan(_ f: BoardFacts) -> LocalAnswer {
        if let why = f.calendarProblem { return LocalAnswer(text: why, detail: "Sin saber qué tienes, no propongo ratos.") }
        let tasks = f.pending.filter { $0.due.map { $0 > f.now } != false }
        let free = tasks.filter { f.reservation($0.id) == nil }
        let week = Button(title: "Ver la semana", action: .showWeek(f.today))
        if free.isEmpty {
            if !tasks.isEmpty { return LocalAnswer(text: "Todo tiene su hueco.", detail: "Está puesto en tu semana.", buttons: [week]) }
            if !f.i.snapshot.hasData(.classroom) {
                return LocalAnswer(text: "No he podido leer Classroom.", detail: "Sin eso no sé qué planificar.", buttons: [week])
            }
            return LocalAnswer(text: f.allRead ? "No queda nada que planificar." : "No veo entregas que planificar.", stones: nextStones(f), buttons: [week])
        }
        let p = f.i.proposal.flatMap { $0.blocks.isEmpty ? nil : $0 } ?? plan(f.i)
        guard let first = p.blocks.first else {
            return LocalAnswer(text: "No encuentro hueco antes del plazo.", detail: SpanishText.sentence(SpanishText.and(free.map { BoardText.clean($0.title) })), buttons: [week])
        }
        let n = p.blocks.count, total = free.count
        let text: String
        if n >= total { text = n == 1 ? "Te cabe la entrega." : "Te caben las \(SpanishText.count(n)) entregas." }
        else { text = "\(n == 1 ? "Te cabe" : "Te caben") \(SpanishText.count(n)) de \(total) entregas." }
        let detail: String
        if f.allRead { detail = n == 1 ? "Con tiempo y sin pisar nada." : "Cada una antes de su plazo y sin pisar nada." }
        else { detail = n == 1 ? "Antes de su plazo." : "Cada una antes de su plazo." }
        let stones = p.blocks.map { b in
            let day = SpanishText.day(b.start, now: f.now, f.cal)
            return Stone(top: SpanishText.clock(b.start, f.cal), bottom: SpanishText.capitalized(day.hasPrefix("el ") ? String(day.dropFirst(3)) : day),
                         tone: f.tone(taskID: b.taskID), isLoose: true)
        }
        return LocalAnswer(text: text, detail: detail, stones: stones,
                           buttons: [Button(title: "Reservar", action: .reservePlan), Button(title: "Verlo antes", action: .showWeek(first.start))])
    }

    /// El nombre corto, salvo que otro curso se quede con el mismo.
    private func courseName(_ c: Course, _ f: BoardFacts) -> String {
        let name = BoardText.clean(c.name), short = BoardText.head(name)
        let shared = f.i.settings.courses.contains { $0.id != c.id && BoardText.folded(BoardText.head(BoardText.clean($0.name))) == BoardText.folded(short) }
        return shared ? name : short
    }

    private func answerCourse(_ id: UUID, _ f: BoardFacts) -> LocalAnswer {
        guard let c = f.i.settings.courses.first(where: { $0.id == id }) else { return LocalAnswer(text: "Ese curso ya no está.") }
        let name = courseName(c, f)
        let total = max(0, c.totalLessons), done = min(total, max(0, c.doneLessons)), left = total - done
        let see = Button(title: "Ver los cursos", action: .showCourse(c.id))
        if total == 0 { return LocalAnswer(text: "No tiene \(c.units).", detail: SpanishText.sentence(name), buttons: [see]) }
        if left == 0 {
            let detail = total == 1 ? "La \(c.unit) de \(name)" : "Las \(total) \(c.units) de \(name)"
            return LocalAnswer(text: "Ya está terminado.", detail: SpanishText.sentence(detail), buttons: [see], progress: 1)
        }
        var detail = "Llevas \(done) de \(total)."
        if let pace = pace(c, f) { detail += " \(pace)" }
        if let next = c.planNext { detail += " Toca: \(SpanishText.sentence(next.short))" }
        return LocalAnswer(text: left == 1 ? "Te falta 1 \(c.unit)." : "Te faltan \(left) \(c.units).", detail: detail,
                           buttons: [startButton(c, done), c.isPlan ? Button(title: "Ver el plan", action: .showCourse(c.id)) : see], progress: c.progress)
    }

    private func startButton(_ c: Course, _ done: Int) -> LocalAnswer.Button {
        Button(title: "Empezar la \(c.unit) \(done + 1)", action: .startTask("course:\(c.id.uuidString)"))
    }

    /// El paso que toca y su práctica.
    private func answerStudy(_ id: UUID, _ f: BoardFacts) -> LocalAnswer {
        guard let c = f.i.settings.courses.first(where: { $0.id == id && $0.isPlan }) else { return LocalAnswer(text: "Ese plan ya no está.") }
        let see = Button(title: "Ver el plan", action: .showCourse(c.id))
        guard let next = c.planNext else {
            return LocalAnswer(text: "Ya está terminado.", detail: SpanishText.sentence(BoardText.clean(c.name)), buttons: [see], progress: 1)
        }
        let done = max(0, c.doneLessons)
        var detail = ["Sesión \(done + 1) de \(c.totalLessons)."]
        // La frase grande va corta: si le falta algo al paso, se dice entero debajo.
        if next.short != next.title { detail.append(SpanishText.sentence(next.title)) }
        if !next.practice.isEmpty { detail.append("Práctica: \(SpanishText.sentence(next.practice))") }
        return LocalAnswer(text: SpanishText.sentence(next.short), detail: detail.joined(separator: " "), buttons: [startButton(c, done), see], progress: c.progress)
    }
}
