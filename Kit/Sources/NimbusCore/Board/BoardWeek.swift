import Foundation

extension BoardMaker {
    private static let shortDays = ["lun", "mar", "mié", "jue", "vie", "sáb", "dom"]
    private static let longDays = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]

    public func week(_ i: BoardInput) -> WeekBoard {
        let f = BoardFacts(i)
        let back = (f.cal.component(.weekday, from: f.today) + 5) % 7
        let monday = f.dayStart(-back)
        let dates = (0..<8).map { f.dayStart($0, from: monday) }
        let reserved = f.reserved
        let proposed = i.proposal?.blocks ?? []
        let asked = f.waitingMails.compactMap { m in f.quote(m).map { (mail: m, quote: $0) } }

        func day(_ n: Int, _ start: Date, _ end: Date) -> WeekDay {
            var items: [(item: WeekItem, start: Date, end: Date, busy: Bool)] = []
            for e in f.events where e.start < end && (e.end > start || e.start >= start) {
                items.append((item(e, start: start, end: end, f), e.start, e.end, e.isBusy && !e.isAllDay))
            }
            for (blocks, kind) in [(reserved, WeekItem.Kind.reserved), (proposed, .proposed)] {
                for b in blocks where b.start < end && b.end > start {
                    var title = BoardText.clean(b.title), about = title
                    // Lo reservado de un plan dice lo que toca ahora. Lo que ya pasó se queda como estaba.
                    if kind == .reserved, b.end > f.now, let c = f.course(taskID: b.taskID), let next = c.planNext {
                        title = next.short
                        about = "\(title), sesión \(max(0, c.doneLessons) + 1) de \(c.totalLessons)"
                    }
                    let from = Self.minute(b.start, start: start, end: end, f.cal)
                    let phrase = "\(about), \(Self.when(b.start, b.end, f))."
                    items.append((WeekItem(id: "\(kind.rawValue):\(b.id)", kind: kind, title: title, short: BoardText.shortWork(title), tone: f.tone(taskID: b.taskID),
                                           from: from, to: max(from + 1, Self.minute(b.end, start: start, end: end, f.cal)), isPast: b.end <= f.now,
                                           phrase: phrase, reference: b.id), b.start, b.end, true))
                }
            }
            for (mail, quote) in asked where quote.date >= start && quote.date < end {
                let person = BoardText.person(mail.fromName)
                let who = person.isEmpty ? "Correo" : person
                let from = Self.minute(quote.date, start: start, end: end, f.cal)
                let day = SpanishText.weekDayName(quote.date, now: f.now, f.cal)
                items.append((WeekItem(id: "asked:\(mail.id)", kind: .asked, title: "¿\(who)?", short: "¿\(BoardText.clipped(who, to: 12))?", tone: .pink,
                                       from: from, to: min(1440, from + Int(MailQuote.assumedDuration / 60)), needsAnswer: true,
                                       phrase: "\(who) te pregunta por \(day) a \(SpanishText.theClock(quote.date, f.cal)).", reference: mail.id, url: mail.url),
                              quote.date, quote.end, true))
            }
            for a in items.indices where items[a].busy {
                items[a].item.clashes = items.indices.contains { b in
                    b != a && items[b].busy && items[a].start < items[b].end && items[b].start < items[a].end
                }
            }
            let sorted = items.map(\.item).sorted { ($0.isAllDay ? 0 : 1, $0.from, $0.to, $0.id) < ($1.isAllDay ? 0 : 1, $1.from, $1.to, $1.id) }
            return WeekDay(date: start, number: f.cal.component(.day, from: start), short: Self.shortDays[n % 7], long: Self.longDays[n % 7],
                           isToday: start == f.today, isPast: start < f.today, items: sorted, dues: dues(start, end, f),
                           isKnown: f.calendarWhole)
        }
        let days = (0..<7).map { day($0, dates[$0], dates[$0 + 1]) }
        // En domingo, además, lo primero del lunes.
        var nextMonday: WeekDay?
        if back == 6 {
            var next = day(7, dates[7], f.dayStart(8, from: monday))
            let first = firstThing(on: dates[7], f)?.id
            next.items = next.items.filter { $0.id == first }
            next.dues = []
            if !next.items.isEmpty || !next.isKnown { nextMonday = next }
        }

        let isProposing = i.proposal.map { !$0.blocks.isEmpty } ?? false
        let possible = isProposing ? i.proposal! : plan(i)
        let said = line(f, weekEnd: dates[7])
        return WeekBoard(days: days, line: said, canPlan: !isProposing && !possible.blocks.isEmpty,
                         hasReservations: reserved.contains { $0.end > f.now }, isProposing: isProposing,
                         planTones: possible.blocks.map { f.tone(taskID: $0.taskID) }, shortLine: said.map(Self.shortened), nextMonday: nextMonday)
    }

    /// Minutos de reloj desde las 0:00 de ese día, recortados al día.
    static func minute(_ d: Date, start: Date, end: Date, _ cal: Calendar) -> Int {
        if d <= start { return 0 }
        if d >= end { return 1440 }
        let c = cal.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// «hoy de 15:30 a 17:00».
    static func when(_ start: Date, _ end: Date, _ f: BoardFacts) -> String {
        let day = SpanishText.weekDayName(start, now: f.now, f.cal)
        // Un plazo tiene hora, no duración.
        if end <= start { return "\(day) a \(SpanishText.theClock(start, f.cal))" }
        return "\(day) de \(SpanishText.clock(start, f.cal)) a \(SpanishText.clock(end, f.cal))"
    }

    private func item(_ e: DayEvent, start: Date, end: Date, _ f: BoardFacts) -> WeekItem {
        let title = BoardText.clean(e.title)
        let from = e.isAllDay ? 0 : Self.minute(e.start, start: start, end: end, f.cal)
        let to = e.isAllDay ? 1440 : min(1440, max(from + 1, Self.minute(e.end, start: start, end: end, f.cal)))
        var phrase: String
        if e.isAllDay {
            phrase = "\(title), \(SpanishText.weekDayName(start, now: f.now, f.cal))."
        } else if e.end.timeIntervalSince(e.start) >= 86400 {
            // De varios días: se dice de cuándo a cuándo, con la fecha si sale de la semana.
            func moment(_ d: Date) -> String {
                let day = abs(SpanishText.days(from: f.now, to: d, f.cal)) <= 6 ? SpanishText.weekDayName(d, now: f.now, f.cal) : "el " + SpanishText.dayMonth(d, f.cal)
                return "\(day) a \(SpanishText.theClock(d, f.cal))"
            }
            phrase = "\(title), desde \(moment(e.start)) hasta \(moment(e.end))."
        } else {
            phrase = "\(title), \(Self.when(e.start, e.end, f))."
        }
        let place = BoardFacts.place(e)
        if !place.isEmpty { phrase += " \(SpanishText.sentence(SpanishText.capitalized(place)))" }
        return WeekItem(id: e.id, title: title, short: BoardText.short(title), tone: f.tone(title: e.title), from: from, to: to, isAllDay: e.isAllDay,
                        isPast: start < f.today || (!e.isAllDay && e.end <= f.now), needsAnswer: e.response == .needsAction && e.source != .coursera,
                        phrase: phrase, url: e.url)
    }

    private func dues(_ start: Date, _ end: Date, _ f: BoardFacts) -> [DueMark] {
        f.i.snapshot.assignments
            .filter { a in a.state == .pending && f.i.work.done[a.id] == nil && a.due.map { $0 >= start && $0 < end } == true }
            // Hoy, antes lo que aún llega: es lo que se lee y lo que arranca «Empezar».
            .sorted { ($0.due! < f.now ? 1 : 0, $0.due!, $0.id) < ($1.due! < f.now ? 1 : 0, $1.due!, $1.id) }
            .map { a in
                let title = BoardText.clean(a.title), short = BoardText.shortWork(a.title), due = a.due!
                let hour = "a \(SpanishText.theClock(due, f.cal))"
                let day = SpanishText.weekDayName(due, now: f.now, f.cal)
                let phrase = due >= f.now ? "\(title), para \(day) \(hour)." : "\(title), venció \(day) \(hour)."
                let label: String
                if let article = BoardText.article(short) {
                    label = "\(article == "los" || article == "las" ? "Vencen" : "Vence") \(article) \(SpanishText.uncapitalized(short))"
                } else {
                    label = "Vence: \(short)"
                }
                return DueMark(id: a.id, short: label, phrase: phrase, tone: f.tone(courseID: a.courseID))
            }
    }

    private static let unsureSend = "No sé si ha salido. Míralo en Gmail antes de repetir."
    private static let unsureReply = "No sé si ha salido una respuesta. Míralo en Gmail antes de repetir."

    /// Los dos avisos que no caben en la talla vertical. El Mac sigue con los largos.
    static func shortened(_ line: String) -> String {
        line == unsureSend || line == unsureReply ? "No sé si ha salido. Míralo en Gmail." : line
    }

    private func line(_ f: BoardFacts, weekEnd: Date) -> String? {
        switch f.i.sending {
        case .holding, .sending: return "Está saliendo tu respuesta."
        case .failed: return "No se ha podido enviar. El texto está guardado."
        case .unsure: return Self.unsureSend
        case .needsPermission: return "Falta tu permiso para enviar."
        case .idle, .sent: break
        }
        if let p = f.i.proposal {
            if p.blocks.isEmpty { return f.calendarProblem.map { "\($0) Sin eso no propongo ratos." } ?? "No encuentro hueco antes del plazo." }
            if p.unplaced.isEmpty {
                // Lo que cae fuera de la semana no se ve en la pantalla.
                let later = p.blocks.filter { $0.start >= weekEnd }
                guard let last = later.map(\.start).max() else { return "Cabe todo." }
                let when = last < f.dayStart(7, from: weekEnd) ? "en la semana que viene" : "más adelante"
                return later.count == p.blocks.count ? "Cabe todo, \(when)." : "Cabe todo, y algo cae \(when)."
            }
            var days: [String] = []
            for b in p.blocks.sorted(by: { $0.start < $1.start }) {
                // Con la fecha a partir de una semana: «el jueves» sería el de esta.
                let day = SpanishText.day(b.start, now: f.now, f.cal)
                if !days.contains(day) { days.append(day) }
            }
            return "No cabe todo. Solo \(SpanishText.and(days))."
        }
        if !f.i.work.attempts.isEmpty { return Self.unsureReply }
        return f.calendarProblem
    }
}
