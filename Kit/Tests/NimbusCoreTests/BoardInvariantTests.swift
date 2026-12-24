import Foundation
import Testing
@testable import NimbusCore

/// Semilla fija: si algo falla, falla igual la próxima vez.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func int(_ r: ClosedRange<Int>) -> Int { Int.random(in: r, using: &self) }
    mutating func one<T>(_ a: [T]) -> T { a[int(0...a.count - 1)] }
    mutating func yes(_ percent: Int) -> Bool { int(1...100) <= percent }
}

private func random(_ d: inout Dice) -> BoardInput {
    // Alrededor de las dos noches de cambio de hora, fin de año y un día cualquiera.
    let base = d.one(["2026-12-23", "2026-12-31", "2027-03-27", "2027-03-28", "2027-10-31", "2027-02-28"])
    let now = at("\(base) 12:00").addingTimeInterval(Double(d.int(-12 * 3600...12 * 3600)))
    let day = madrid.startOfDay(for: now)
    func moment(_ from: Int, _ to: Int) -> Date {
        day.addingTimeInterval(Double(d.int(from * 96...to * 96)) * 900 + (d.yes(20) ? Double(d.int(1...899)) : 0))
    }
    let titles = ["", "Física", "Grupo de estudio", "Laboratorio de Física", "Cálculo", "  Tutoría   con García ", "Problemas del tema 7",
                  "Un título larguísimo que no cabe de ninguna forma en una cápsula pequeña", "Informe", "Otorrinolaringología"]
    var events: [DayEvent] = []
    for n in 0..<d.int(0...14) {
        let start = moment(-3, 8)
        let allDay = d.yes(8)
        var e = ev("e\(n)", start, start.addingTimeInterval(Double(d.one([0, 1800, 3600, 5400, 9000, 43200, 100_000]))), title: d.one(titles), allDay: allDay,
                   busy: d.yes(85), response: d.one([.accepted, .needsAction, .declined, .none, .tentative]))
        e.location = d.yes(30) ? d.one(["", "Aula 12", "Sala\nB"]) : nil
        events.append(e)
    }
    let assignments = (0..<d.int(0...6)).map { n in
        task("t\(n)", d.yes(12) ? nil : moment(-9, 12), course: "c\(d.int(1...4))", name: d.one(["Cálculo", "Física", "Historia", ""]), title: d.one(titles),
             state: d.yes(80) ? .pending : d.one([.turnedIn, .returned]))
    }
    let phrases = ["¿Quedamos mañana a las 16:00?", "¿El jueves a las 5 de la tarde?", "Una pregunta", "", "¿Puedes hoy a las 23:00?", "¿El 2 a las 10?",
                   "¿Te viene bien pasado mañana a las 00:30?"]
    let mails = (0..<d.int(0...4)).map { n in
        letter("m\(n)", d.one(phrases), now.addingTimeInterval(-Double(d.int(0...3 * 86400))), text: d.yes(30) ? d.one(phrases) : "", from: d.one(["García", "", "a@example.com", "Prof. Ana Ruiz"]))
    }
    let states: [SourceStatus.State] = [.offline, .needsReconnect, .missingPermission, .notConnected, .partial("No he podido leer uno de tus calendarios."),
                                        .failed("Google no responde.")]
    var down: [Source: SourceStatus.State] = [:]
    for s in [Source.calendar, .classroom, .gmail] where d.yes(18) { down[s] = d.one(states) }

    var w = WorkBook()
    for a in assignments {
        if d.yes(12) { w.done[a.id] = now }
        if d.yes(40) { w.minutes[a.id] = d.one([0, 15, 50, 90, 240, 900]) }
        if d.yes(10) { w.left[a.id] = d.int(0...4000) }
        if d.yes(12) { let s = moment(-1, 5); w.reserved.append(WorkBlock(id: "r\(a.id)", taskID: a.id, title: a.title, start: s, end: s.addingTimeInterval(3600))) }
    }
    if d.yes(20) { w.session = WorkSession(taskID: assignments.first?.id ?? "ida", startedAt: now.addingTimeInterval(-Double(d.int(0...200_000))), seconds: d.int(0...5400)) }
    for m in mails {
        if d.yes(8) { w.answered[m.id] = now }
        if d.yes(8) { w.snoozed[m.id] = now.addingTimeInterval(Double(d.int(-7200...7200))) }
    }
    let courses = (0..<d.int(0...4)).map { _ in
        Course(name: d.one(["", "Álgebra lineal", "Lógica"]), totalLessons: d.int(0...40), doneLessons: d.int(0...45), minutesPerLesson: d.one([0, 30, 45]),
               suggestedDate: d.yes(30) ? moment(-5, 60) : nil, isPaused: d.yes(15))
    }
    var i = input(snap(events: events, work: assignments, mails: mails, down: down), now, work: w, courses: courses)
    if let m = mails.first, d.yes(20) {
        i.sending = d.one([.holding(mailID: m.id), .sending(mailID: m.id), .sent(mailID: m.id), .failed(mailID: m.id, reason: ""), .unsure(mailID: m.id), .needsPermission(mailID: m.id)])
    }
    if d.yes(25) { i.proposal = maker.plan(i) }
    return i
}

/// Todo lo que la ventana escribiría.
private func texts(_ i: BoardInput) -> [String] {
    var out: [String] = []
    let t = maker.today(i)
    if let n = t.next { out += [n.clock, n.title] + n.lines }
    if let c = t.task { out += [c.title] + c.lines }
    if let w = t.waiting { out += [w.title, w.detail, w.actionTitle] }
    for w in maker.waitingCards(BoardFacts(i)) { out += [w.title, w.detail, w.actionTitle] }
    if let e = t.empty { out.append(e) }
    let week = maker.week(i)
    if let l = week.line { out.append(l) }
    for day in week.days {
        for x in day.items { out += [x.title, x.short, x.phrase] }
        for x in day.dues { out += [x.short, x.phrase] }
    }
    for c in maker.courses(i) { out += [c.name, c.phrase] }
    let suggestions = maker.suggestions(i)
    out += suggestions.map(\.text)
    var kinds = suggestions.map(\.kind)
    kinds += [.clash(day: i.now), .plan, .now]
    for k in kinds {
        let a = maker.answer(k, i)
        out.append(a.text)
        if let d = a.detail { out.append(d) }
        for s in a.stones { out += [s.top, s.bottom] }
        out += a.buttons.map(\.title)
    }
    for m in i.snapshot.mails {
        guard let r = maker.reply(to: m.id, i) else { continue }
        out += [r.to, r.subject, r.opening]
        for o in r.options { out += [o.stone.top, o.stone.bottom, o.text] }
    }
    return out
}

@Suite struct BoardInvariantTests {
    @Test func dosMilDias() {
        var d = Dice(state: 20261223)
        var proposed = 0
        for round in 0..<2000 {
            let i = random(&d)
            let f = BoardFacts(i)

            let plan = maker.plan(i)
            proposed += plan.blocks.count
            if !i.snapshot.hasData(.calendar) { #expect(plan.blocks.isEmpty, "\(round)") }
            var taken = i.snapshot.events.filter { $0.response != .declined && $0.isBusy && !$0.isAllDay }.map { ($0.start, $0.end) }
            taken += f.reserved.map { ($0.start, $0.end) }
            taken += f.waitingMails.compactMap { m in f.quote(m).map { ($0.date, $0.end) } }
            for b in plan.blocks {
                #expect(b.start >= i.now && b.end > b.start, "\(round)")
                #expect(!taken.contains { b.start < $0.1 && b.end > $0.0 && $0.1 > $0.0 }, "\(round): pisa algo")
                taken.append((b.start, b.end))
                let a = i.snapshot.assignments.first { $0.id == b.taskID }
                #expect(a?.state == .pending && i.work.done[b.taskID] == nil, "\(round)")
                if let due = a?.due { #expect(b.end <= due, "\(round): pasa del plazo") }
                let from = madrid.dateComponents([.hour, .minute], from: b.start), to = madrid.dateComponents([.hour, .minute], from: b.end)
                #expect(from.hour! >= 9 && to.hour! * 60 + to.minute! <= 21 * 60 && madrid.isDate(b.start, inSameDayAs: b.end), "\(round)")
            }

            let allRead = [Source.calendar, .classroom, .gmail].allSatisfy { i.snapshot.statuses[$0]?.state == .ok }
            for s in texts(i) {
                #expect(!s.trimmingCharacters(in: .whitespaces).isEmpty, "\(round)")
                #expect(!s.contains("  ") && !s.contains("\n") && !s.contains("..") , "\(round): \(s)")
                #expect(s.range(of: #"\bnil\b|Optional\("#, options: .regularExpression) == nil, "\(round): \(s)")
                if !allRead { #expect(s.range(of: #"(?i)\b(libre|nada)\b"#, options: .regularExpression) == nil, "\(round): \(s)") }
            }

            let week = maker.week(i)
            #expect(week.days.count == 7 && Set(week.days.map(\.date)).count == 7, "\(round)")
            for day in week.days {
                #expect(Set(day.items.map(\.id)).count == day.items.count, "\(round)")
                for x in day.items { #expect(x.from >= 0 && x.to <= 1440 && x.to > x.from, "\(round): \(x.from)-\(x.to)") }
                if i.snapshot.statuses[.calendar]?.state != .ok { #expect(!day.isKnown) }
            }
            #expect(maker.today(i) == maker.today(i))
        }
        #expect(proposed > 1000, "si casi no se propone, la prueba no prueba nada")
    }

    /// El ejemplo, a cualquier hora de cualquier día.
    @Test func elEjemploSiempreCuentaSuDia() {
        for day in 21...27 {
            for hour in ["00:10", "08:00", "13:05", "16:30", "23:50"] {
                let now = at("2026-12-\(day) \(hour)")
                let i = sample(now)
                let cards = maker.waitingCards(BoardFacts(i))
                #expect(cards.first?.title.hasPrefix("¿Tutoría con García ") == true, "\(day) \(hour)")
                #expect(cards.first?.detail == "Choca con Grupo de estudio.", "\(day) \(hour)")
                #expect(cards.count == 3 && maker.today(i).task != nil && maker.today(i).next != nil, "\(day) \(hour)")
                #expect(maker.reply(to: "sample-mail", i)?.options.map(\.stone.top) == ["17:30", "16:00"], "\(day) \(hour)")
                #expect(maker.suggestions(i).count == 4)
                let w = maker.week(i)
                #expect(w.days.prefix(5).allSatisfy { !$0.items.isEmpty }, "\(day) \(hour)")
                #expect(maker.plan(i).blocks.count >= 2, "\(day) \(hour)")
            }
        }
    }
}
