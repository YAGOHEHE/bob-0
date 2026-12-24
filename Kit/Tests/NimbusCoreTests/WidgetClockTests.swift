import Foundation
import Testing
@testable import NimbusCore

@Suite struct WidgetTextTests {
    func hour(_ at: Date, isNow: Bool = false, day: String? = nil) -> HourEvent { HourEvent(clock: "", title: "", tone: .cream, at: at, isNow: isNow, day: day) }

    @Test func cuantoFalta() {
        let e = hour(h("15:30"))
        #expect(WidgetText.when(e, now: h("13:05")) == "En 2 h 25 min")
        #expect(WidgetText.when(e, now: h("13:02")) == "En 2 h 25 min")
        #expect(WidgetText.when(e, now: h("14:26")) == "En 1 h")
        #expect(WidgetText.when(e, now: h("14:31")) == "En 59 min")
        #expect(WidgetText.when(e, now: h("15:22").addingTimeInterval(59)) == "En 8 min")
        #expect(WidgetText.when(e, now: h("15:30")) == "Ahora")
        #expect(WidgetText.when(hour(h("15:30"), isNow: true), now: h("14:50")) == "Acaba en 40 min")
        #expect(WidgetText.when(hour(h("15:30"), day: "Mañana"), now: h("13:00")) == "Mañana")
        #expect(WidgetText.spokenWhen(e, now: h("13:05")) == "en 2 horas y 25 minutos")
        #expect(WidgetText.spokenWhen(e, now: h("14:29")) == "en 1 hora")
        #expect(WidgetText.spokenWhen(hour(h("15:30"), day: "El viernes"), now: h("13:00")) == "el viernes")
    }

    @Test func elHueco() {
        func span(_ now: String) -> [String] { let s = WidgetText.span(until: h("15:30"), now: h(now)); return [s.number, s.unit] }
        #expect(span("14:45") == ["45", "min"] && span("13:30") == ["2", "h"] && span("13:05") == ["2", "h 25"])
        #expect(span("15:30") == ["1", "min"])
    }

    @Test func dias() {
        func days(_ d: String) -> String { let r = WidgetText.days(until: at(d), now: h("23:00"), calendar: madrid); return r.number + (r.unit.map { " " + $0 } ?? "") }
        #expect(days("2026-12-23 01:00") == "Hoy" && days("2026-12-24 00:00") == "Mañana" && days("2027-01-04 09:00") == "12 días" && days("2026-12-22 09:00") == "Ya fue")
        #expect(WidgetText.due(nil, now: h("13:00"), calendar: madrid).number == "Sin fecha")
        #expect(WidgetText.due(h("12:00"), now: h("13:00"), calendar: madrid).number == "Vencida")
        #expect(WidgetText.due(h("23:59"), now: h("13:00"), calendar: madrid).number == "Hoy")
    }

    @Test func plazos() {
        func line(_ d: String) -> String { WidgetText.deadline(at(d), now: h("13:00"), calendar: madrid) }
        #expect(line("2026-12-23 23:59") == "Hoy a las 23:59")
        #expect(line("2026-12-24 09:00") == "Mañana a las 9:00")
        #expect(line("2026-12-25 12:00") == "El viernes a las 12:00")
        #expect(line("2027-01-08 01:00") == "El 8 de enero a la 1:00")
        #expect(line("2026-12-19 12:00") == "Hace 4 días")
    }

    @Test func leido() {
        func read(_ d: String?, _ now: String = "2026-12-23 13:00") -> String? { WidgetText.read(d.map(at), now: at(now), calendar: madrid) }
        #expect(read(nil) == nil && read("2026-12-23 11:00") == nil)
        #expect(read("2026-12-23 08:10") == "Leído a las 8:10")
        #expect(read("2026-12-22 23:10") == "Leído ayer a las 23:10")
        #expect(read("2026-01-12 09:00") == "Leído el 12 ene")
    }
}

@Suite struct WidgetTicksTests {
    let d = deck(snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física")]), h("13:02"))
    func schedule(_ kind: WidgetKind, _ extra: [Date] = []) -> WidgetSchedule { WidgetTicks.schedule(for: kind, deck: d, now: h("13:02"), calendar: madrid, extra: extra) }
    func ticks(_ kind: WidgetKind, _ extra: [Date] = []) -> [Date] { schedule(kind, extra).dates }

    /// Entre dos entradas seguidas, lo escrito no cambia en ningún minuto, hasta que se vuelve a pedir.
    @Test func entreDosEntradasNoCambiaNada() {
        let next = ticks(.next), refresh = schedule(.next).refresh
        #expect(next.first == h("13:02") && next == next.sorted() && Set(next).count == next.count && next.count <= 60)
        var entry = 0, t = h("13:02")
        while t < refresh ?? h("17:00") {
            while entry + 1 < next.count && next[entry + 1] <= t { entry += 1 }
            let shown = WidgetText.when(event(d.next.value(at: next[entry]))!, now: next[entry])
            let real = WidgetText.when(event(d.next.value(at: t))!, now: t)
            #expect(shown == real, "\(t): \(shown) / \(real)")
            t += 60
        }
    }

    @Test func cadaUnoLoSuyo() {
        #expect(ticks(.free).contains(h("14:46")) && ticks(.next).contains(h("14:46")))
        #expect(ticks(.day).contains(h("17:00")) && !ticks(.day).contains(h("14:46")))
        #expect(ticks(.course, [h("13:04")]) == [h("13:02"), h("13:04")])
        let weather = ticks(.weather)
        #expect(weather.count == 1, "sin tiempo, nada más que ahora")
        // «Leído a las…» a las dos horas justas.
        #expect(ticks(.waiting).contains(h("15:02").addingTimeInterval(1)))
        #expect(ticks(.countdown, [at("2026-12-29 00:00")]).contains(at("2026-12-27 00:00")))
        for kind in WidgetKind.allCases {
            // Sin nada que cambie, no se pide hasta medianoche.
            #expect(WidgetTicks.schedule(for: kind, deck: nil, now: h("13:00"), calendar: madrid) == WidgetSchedule(dates: [h("13:00")], refresh: at("2026-12-24 00:00")))
            #expect(ticks(kind).count <= 60 && ticks(kind, [h("12:00")]).allSatisfy { $0 >= h("13:02") })
        }
    }

    @Test func siNoCabenSeQuedanLasProximas() {
        let extra = (1...400).map { h("13:02").addingTimeInterval(Double($0)) }
        let s = schedule(.course, extra)
        #expect(s.dates.count == 60 && s.dates.last == extra[58] && s.refresh == s.dates[39])
    }

    /// Lo que se lee en el widget a una hora, sin contar el dibujo.
    private func shown(_ kind: WidgetKind, _ d: WidgetDeck, at entry: Date) -> String {
        func when(_ piece: HourPiece?) -> String { event(piece).map { "\($0) \(WidgetText.when($0, now: entry))" } ?? "\(String(describing: piece))" }
        switch kind {
        case .free:
            guard case .free(let end, let before)? = d.free.value(at: entry) else { return "\(String(describing: d.free.value(at: entry)))" }
            let span = WidgetText.span(until: end, now: entry)
            return "\(span.number) \(span.unit) \(before)"
        case .day: return "\(String(describing: d.day.value(at: entry))) \(caps(d.day.value(at: entry))?.map { $0.end <= entry } ?? [])"
        default: return when(d.next.value(at: entry))
        }
    }

    /// Pidiéndola otra vez en `refresh`, como hará macOS, no hay ni un minuto con lo escrito atrasado. Devuelve cuántas veces se pide.
    @discardableResult private func followed(_ kind: WidgetKind, _ d: WidgetDeck, from: Date, to end: Date, sourceLocation: SourceLocation = #_sourceLocation) -> Int {
        var start = from, asked = 0
        while start < end {
            let s = WidgetTicks.schedule(for: kind, deck: d, now: start, calendar: madrid)
            asked += 1
            #expect(s.dates.first == start && s.dates.count <= 60 && s.dates == s.dates.sorted() && Set(s.dates).count == s.dates.count, sourceLocation: sourceLocation)
            var entry = 0, t = start
            while t < min(s.refresh ?? end, end) {
                while entry + 1 < s.dates.count && s.dates[entry + 1] <= t { entry += 1 }
                let was = shown(kind, d, at: s.dates[entry]), real = shown(kind, d, at: t)
                if was != real { Issue.record("\(kind) \(t): \(was) / \(real)", sourceLocation: sourceLocation); return asked }
                t += 60
            }
            guard let refresh = s.refresh else { break }
            #expect(refresh > start && (s.dates.count == 1 || refresh == s.dates[39]), sourceLocation: sourceLocation)
            start = refresh
        }
        return asked
    }

    /// El caso real: mañana a las 10:00, visto hoy a las 14:00.
    @Test func algoMañanaVistoHoy() {
        let d = deck(snap(events: [ev("c", at("2026-12-24 10:00"), at("2026-12-24 11:00"), title: "Clase")]), h("14:00"))
        for kind in [WidgetKind.next, .free, .today, .day] {
            followed(kind == .today ? .next : kind, d, from: h("14:00"), to: at("2026-12-24 11:00"))
            let s = WidgetTicks.schedule(for: kind, deck: d, now: h("14:00"), calendar: madrid)
            #expect(s.dates.count <= 60, "\(kind)")
            // Aunque tarde en volver a pedirse: cambia de día a su hora, empieza a su hora y la cuenta no va atrasada ni una hora.
            if kind == .next || kind == .today {
                #expect(s.dates.contains(at("2026-12-24 00:00")))
                var t = h("14:00")
                while t < s.dates.last! {
                    let entry = s.dates.last { $0 <= t }!
                    #expect(d.next.value(at: entry) == d.next.value(at: t), "\(kind) \(t)")
                    if let e = event(d.next.value(at: t)), e.day == nil { #expect(t.timeIntervalSince(entry) < 3600, "\(kind) \(t)") }
                    t += 60
                }
                #expect(s.dates.last! >= at("2026-12-24 10:00"), "\(kind)")
            }
        }
    }

    @Test func conElDiaLlenoNoSePierdeNingunCambio() {
        let events = (0..<28).map { n in
            let start = h("08:00").addingTimeInterval(Double(n) * 1800)
            return ev("\(n)", start, start.addingTimeInterval(1200), title: "Cosa \(n)")
        }
        let d = deck(snap(events: events), h("07:00"))
        for kind in [WidgetKind.next, .free] {
            #expect(followed(kind, d, from: h("07:00"), to: h("22:00")) > 1)
        }
        // El día solo cambia al empezar y acabar cada cosa: cabe de una vez.
        #expect(followed(.day, d, from: h("07:00"), to: h("22:00")) == 1)
        let s = WidgetTicks.schedule(for: .next, deck: d, now: h("07:00"), calendar: madrid)
        let refresh = s.refresh!
        #expect(s.dates.count == 60)
        // Después de `refresh`, los cambios en orden y sin saltarse ninguno.
        let changes = d.next.beats.map(\.from).filter { $0 > refresh && $0 <= s.dates.last! }
        #expect(!changes.isEmpty && changes.allSatisfy(s.dates.contains))
    }

    /// Con una sola entrada, «al acabar la última» sería «ya», una y otra vez.
    @Test func sinNadaQueCambieNoSePideEnSeguida() {
        #expect(schedule(.course) == WidgetSchedule(dates: [h("13:02")], refresh: at("2026-12-24 00:00")))
        // Con el plazo de «Deshacer», al acabar la última.
        #expect(schedule(.course, [h("13:04")]).refresh == nil)
    }

    /// Dos días de clases: los cambios de mañana no dejan sin horas en punto a esta tarde.
    @Test func conLaColaLlenaLaCuentaNoSeQuedaAtras() {
        let events = ["2026-12-23", "2026-12-24"].flatMap { day in
            [("08:30", "09:25"), ("09:30", "10:25"), ("11:00", "11:55"), ("12:00", "12:55"), ("17:30", "18:30"), ("20:00", "21:00")].map {
                ev("\(day) \($0.0)", at("\(day) \($0.0)"), at("\(day) \($0.1)"), title: "Clase")
            }
        }
        let d = deck(snap(events: events), h("11:50"))
        let s = WidgetTicks.schedule(for: .next, deck: d, now: h("11:50"), calendar: madrid)
        var t = s.refresh!
        while t < min(s.dates.last!, h("21:00")) {
            let entry = s.dates.last { $0 <= t }!
            #expect(d.next.value(at: entry) == d.next.value(at: t), "\(t)")
            #expect(t.timeIntervalSince(entry) < 3600, "\(t)")
            t += 60
        }
    }

    /// Pasada la medianoche, lo de esa tarde queda a más de 12 h y la cuenta tiene que moverse igual.
    @Test func aMasDeDoceHorasLaCuentaTambienSeMueve() {
        let d = deck(snap(events: [ev("c", at("2026-12-24 20:00"), at("2026-12-24 21:00"), title: "Cena")]), h("22:00"))
        for kind in [WidgetKind.next, .free] {
            followed(kind, d, from: at("2026-12-24 00:05"), to: at("2026-12-24 20:00"))
        }
    }

    /// En Santiago la hora cambia a medianoche: ese día empieza a la 1:00, los siguientes no.
    @Test func lasMedianochesNoSeCorrenConElCambioDeHora() {
        var santiago = madrid
        santiago.timeZone = TimeZone(identifier: "America/Santiago")!
        func day(_ n: Int) -> Date { santiago.startOfDay(for: santiago.date(from: DateComponents(year: 2026, month: 9, day: n, hour: 12))!) }
        let d = deck(nil, day(4), calendar: santiago)
        let dates = WidgetTicks.schedule(for: .countdown, deck: d, now: day(4).addingTimeInterval(3600), calendar: santiago, extra: [day(10)]).dates
        #expect((5...10).allSatisfy { dates.contains(day($0)) })
    }

    @Test func elPlazoDeDeshacerNoLoEchaLaCuenta() {
        // La cuenta minuto a minuto llena la línea; lo de después sigue entrando.
        let press = h("16:58").addingTimeInterval(30)
        #expect(schedule(.next).refresh.map { $0 < press } == true && ticks(.next, [press]).contains(press))
    }
}

@Suite struct WidgetChangesTests {
    let id = UUID()
    func counted(_ done: Int, _ total: Int, _ actions: [WidgetAction], applied: [UUID] = []) -> WidgetDeck {
        var d = sampleDeck()
        d.courses = [CoursePiece(id: id, name: "A", done: done, total: total, tone: .paper)]
        d.applied = applied
        return d.counting(actions)
    }

    @Test func cuentaLasPulsaciones() {
        let one = WidgetAction(kind: .lessonDone(id), at: h("13:00")), undo = WidgetAction(kind: .lessonUndone(id, of: one.id), at: h("13:01"))
        #expect(counted(3, 10, [one]).courses[0].done == 4)
        #expect(counted(3, 10, [one, one]).courses[0].done == 4)
        #expect(counted(3, 10, [undo, one]).courses[0].done == 3)
        #expect(counted(3, 10, [one]).counting([one]).courses[0].done == 4)
        // Ya apuntada por la app: no se cuenta dos veces, pero sí se deshace.
        #expect(counted(4, 10, [one], applied: [one.id]).courses[0].done == 4)
        #expect(counted(4, 10, [undo], applied: [one.id]).courses[0].done == 3)
        #expect(counted(4, 10, [undo, WidgetAction(kind: .lessonUndone(id, of: one.id), at: h("13:02"))], applied: [one.id]).courses[0].done == 3)
        #expect(counted(4, 10, [undo]).courses[0].done == 4, "no se sabe qué deshace")
        #expect(counted(10, 10, [one]).courses[0].done == 10 && counted(10, 10, [one, undo]).courses[0].done == 10)
        #expect(counted(1, 10, [WidgetAction(kind: .lessonDone(UUID()), at: h("13:00"))]).applied.isEmpty)
    }

    @Test func conLaMismaHoraSeDeshaceDespuesAunqueElIdOrdeneAntes() throws {
        let done = WidgetAction(id: UUID(uuidString: "FFFFFFFF-0000-4000-8000-000000000000")!, kind: .lessonDone(id), at: h("13:00"))
        let undo = WidgetAction(id: UUID(uuidString: "00000000-0000-4000-8000-000000000000")!, kind: .lessonUndone(id, of: done.id), at: h("13:00"))
        #expect(counted(3, 10, [undo, done]).courses[0].done == 3)
        // También si el reloj se ha atrasado entre las dos.
        let early = WidgetAction(kind: .lessonUndone(id, of: done.id), at: h("12:59"))
        #expect(counted(3, 10, [early, done]).courses[0].done == 3)
        let group = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: group) }
        let inbox = WidgetInbox(group: group), now = Date()
        var a = done, b = undo
        a.at = now; b.at = now
        try inbox.drop(b); try inbox.drop(a)
        #expect(inbox.pending() == [a, b])
    }

    @Test func soloCambiaLoQueCambia() {
        let s = snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física")])
        let old = deck(s, h("13:05"))
        #expect(old.changed(from: nil).count == 12)
        #expect(old.changed(from: old).isEmpty)
        #expect(deck(s, h("13:40")).changed(from: old).isEmpty, "solo ha pasado el rato")
        #expect(deck(s, h("15:40")).changed(from: deck(s, h("15:35"))).isEmpty)
        let hourLater = deck(s, h("14:05")).changed(from: old)
        #expect(hourLater == Set(WidgetKind.allCases).subtracting([.weather, .course]), "lo leído cambia de hora")
        var mail = s
        mail.mails = [letter("m", "Jueves", h("12:00"))]
        #expect(deck(mail, h("13:05")).changed(from: old) == [.waiting, .face, .today])
        var course = old
        course.courses = [CoursePiece(id: id, name: "A", done: 1, total: 2, tone: .paper)]
        #expect(course.changed(from: old) == [.course])
    }
}

@Suite struct WidgetInboxTests {
    let group = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-\(UUID().uuidString)")

    @Test func dejaYRecoge() throws {
        let inbox = WidgetInbox(group: group)
        defer { try? FileManager.default.removeItem(at: group) }
        #expect(inbox.pending().isEmpty)
        let now = Date()
        let a = WidgetAction(kind: .lessonDone(UUID()), at: now.addingTimeInterval(-60)), b = WidgetAction(kind: .lessonUndone(UUID(), of: a.id), at: now)
        try inbox.drop(b); try inbox.drop(a); try inbox.drop(a)
        #expect(inbox.pending() == [a, b])
        let mode = { (url: URL) in try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as! Int }
        #expect(try mode(inbox.directory) == 0o700)
        for f in try FileManager.default.contentsOfDirectory(atPath: inbox.directory.path) { #expect(try mode(inbox.directory.appendingPathComponent(f)) == 0o600) }
        inbox.remove([a.id])
        #expect(inbox.pending() == [b])
        inbox.clear()
        #expect(inbox.pending().isEmpty && !FileManager.default.fileExists(atPath: inbox.directory.path))
    }

    @Test func laBasuraSeBorraYNoCuenta() throws {
        let inbox = WidgetInbox(group: group)
        defer { try? FileManager.default.removeItem(at: group) }
        let good = WidgetAction(kind: .lessonDone(UUID()), at: Date())
        try inbox.drop(good)
        try inbox.drop(WidgetAction(kind: .lessonDone(UUID()), at: Date().addingTimeInterval(-8 * 86400)))
        let other = try JSONEncoder().encode(WidgetAction(kind: .lessonDone(UUID()), at: Date()))
        for (name, data) in [("a.json", Data("{roto".utf8)), ("vacio", Data()), ("otro-nombre.json", other), ("grande.json", Data(count: 100_000))] {
            try data.write(to: inbox.directory.appendingPathComponent(name))
        }
        try FileManager.default.createDirectory(at: inbox.directory.appendingPathComponent("carpeta"), withIntermediateDirectories: true)
        try Data().write(to: inbox.directory.appendingPathComponent(".a-medias.tmp"))
        #expect(inbox.pending() == [good])
        #expect(try FileManager.default.contentsOfDirectory(atPath: inbox.directory.path).sorted() == [".a-medias.tmp", "\(good.id.uuidString).json"])
    }
}

@Suite struct WidgetFreeDeadlineTests {
    /// Un plazo de Coursera tiene hora: «Hueco libre» no puede saltárselo.
    @Test func elPlazoDeCourseraCuenta() {
        let friday = ev("c", at("2026-12-25 10:00"), at("2026-12-25 11:00"), title: "Clase")
        func deadline(_ d: Date) -> WidgetDeck { deck(snap(events: [ev("k", d, d, title: "Entrega Coursera", source: .coursera), friday]), h("14:00")) }
        let today = deadline(h("20:00"))
        #expect(say(today.free.value(at: h("14:00")))?.detail == "Nada hasta las 20:00.")
        #expect(say(today.free.value(at: h("20:01")))?.detail == "Nada hasta el viernes.")
        let tomorrow = deadline(at("2026-12-24 20:00"))
        #expect(say(tomorrow.free.value(at: h("14:00")))?.detail == "Nada hasta mañana a las 20:00.")
        #expect(say(tomorrow.free.value(at: at("2026-12-24 00:30")))?.detail == "Nada hasta las 20:00.")
    }
}
