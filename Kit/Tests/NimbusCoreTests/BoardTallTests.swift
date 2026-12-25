import Foundation
import Testing
@testable import NimbusCore

private func board(_ s: Snapshot, _ now: Date, work: WorkBook = WorkBook(), courses: [Course] = [], calendar: Calendar = madrid) -> TodayBoard {
    maker.today(input(s, now, work: work, courses: courses, calendar: calendar))
}
private func kind(_ b: TodayBoard, _ now: Date, _ calendar: Calendar = madrid) -> TodayDrawing.Kind { b.drawing(now: now, calendar: calendar).kind }

/// El día lleno del dibujo 03: Física, y cuatro más con dos choques.
private let full = snap(events: [
    ev("fisica", h("15:30"), h("17:00"), title: "Física"), ev("algebra", h("16:00"), h("17:00"), title: "Álgebra lineal"),
    ev("entreno", h("18:00"), h("19:30"), title: "Entrenamiento"), ev("repaso", h("18:30"), h("19:00"), title: "Repaso"),
    ev("cena", h("19:30"), h("20:00"), title: "Cena con Sam"),
], work: [task("x", h("23:59"))])

@Suite struct BoardTallTests {
    @Test func loQueQuedaHoyConElDiaLleno() throws {
        let b = board(full, h("13:05"))
        let later = try #require(b.later)
        #expect(later.count == 4 && later.isFull && later.head == "4 más" && later.foot == "y dos choques")
        #expect(later.clock == "16:00" && later.title == "Álgebra lineal" && later.until == "20:00" && later.behind.count == 2)
        #expect(b.clashes.map(\.ids) == [["fisica", "algebra"], ["entreno", "repaso"]])
        let next = try #require(b.next)
        #expect(next.clashLine == "Choca con Álgebra lineal." && next.tallLines == ["En 2 h 25 min", "Choca con Álgebra lineal."])
        // Lo que ya ven el Mac y los widgets no cambia.
        #expect(next.lines == ["En 2 h 25 min"])
        #expect(next.countdown == "En 2 h 25 min" && next.start == h("15:30") && next.end == h("17:00"))
    }

    @Test func unaSolaDespuesDiceHoraYNombre() {
        let s = snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física"), ev("e", h("18:00"), h("19:30"), title: "Entrenamiento")])
        let l = board(s, h("13:00")).later
        #expect(l?.head == "18:00" && l?.foot == "Entrenamiento" && l?.isFull == false && l?.behind == [])
        #expect(board(s, h("17:00")).later == nil)
    }

    @Test func sinChoquesSeDiceHastaCuando() {
        let s = snap(events: [ev("a", h("15:00"), h("16:00")), ev("b", h("16:00"), h("17:00")), ev("c", h("19:00"), h("20:00"))])
        #expect(board(s, h("13:00")).later?.foot == "hasta las 20:00")
    }

    @Test func tresSolapadosSonUnChoque() {
        let s = snap(events: [ev("a", h("15:00"), h("18:00"), title: "A"), ev("b", h("15:30"), h("16:00"), title: "B"), ev("c", h("17:00"), h("19:00"), title: "C")])
        let b = board(s, h("13:00"))
        #expect(b.clashes.map(\.ids) == [["a", "b", "c"]] && b.later?.foot == "y un choque")
        #expect(b.next?.clashLine == "Choca con dos cosas.")
        // En Semana, el mismo grupo; y B no choca con C.
        let day = maker.week(input(s, h("13:00"))).days[2]
        #expect(day.clashGroups.map { $0.map(\.id) } == [["a", "b", "c"]])
        #expect(day.clashes(with: day.items[1]).map(\.id) == ["a"])
        #expect(day.clashes(with: day.items[0]).map(\.id) == ["b", "c"])
    }

    @Test func todoElDiaDisponiblesYPlazosNoChocan() {
        let s = snap(events: [ev("dia", h("00:00"), at("2026-12-24 00:00"), allDay: true), ev("libre", h("15:00"), h("16:00"), busy: false),
                              ev("plazo", h("15:30"), h("15:30"), source: .coursera), ev("a", h("15:00"), h("17:00"))])
        let b = board(s, h("13:00"))
        #expect(b.clashes.isEmpty && b.next?.id == "a" && b.next?.clashLine == nil)
        #expect(b.later?.count == 1 && b.later?.clock == "15:30")
    }

    @Test func laClaseEnMarcha() {
        let s = snap(events: [ev("c", h("12:00"), h("14:00"), title: "Física"), ev("d", h("16:00"), h("17:00"))])
        let b = board(s, h("13:20"))
        #expect(b.next?.isNow == true && b.next?.countdown == "Acaba en 40 min" && b.later?.count == 1)
        #expect(kind(b, h("13:20")) == .due)
    }

    @Test func todosLosQueEsperan() {
        let b = maker.today(sample())
        #expect(b.allWaiting.count == b.moreWaiting + 1 && b.allWaiting.first == b.waiting)
        #expect(board(snap(), h("13:00")).allWaiting.isEmpty)
    }

    @Test func loPrimeroDeManana() throws {
        var e = ev("h", at("2026-12-24 11:00"), at("2026-12-24 12:30"), title: "Historia")
        e.location = "Aula 7"
        let s = snap(events: [e, ev("luego", at("2026-12-24 16:00"), at("2026-12-24 17:00")),
                              ev("noche", h("23:00"), at("2026-12-24 01:00")), ev("dia", at("2026-12-24 00:00"), at("2026-12-25 00:00"), allDay: true)])
        let t = try #require(board(s, h("13:00")).tomorrow)
        #expect(t.id == "h" && t.clock == "11:00" && t.title == "Historia" && t.place == "Aula 7" && t.label == "Mañana, aula 7")
        #expect(board(snap(), h("13:00")).tomorrow == nil)
        #expect(board(snap(events: [e], down: [.calendar: .offline]), h("13:00")).tomorrow == nil)
    }

    @Test func diaSinNada() {
        let b = board(snap(), h("13:00"))
        #expect(b.later == nil && b.clashes.isEmpty && b.next == nil)
        #expect(b.drawing(now: h("13:00"), calendar: madrid) == TodayDrawing(kind: .free, hasHour: false))
    }

    @Test func losCincoDibujos() {
        let clase = ev("f", h("15:30"), h("17:00"), title: "Física")
        let mail = letter("m", "Tutoría", h("11:00"), text: "¿Te viene bien el viernes a las 16:00?")
        let both = snap(events: [clase], work: [task("x", h("23:59"))], mails: [mail])
        #expect(kind(board(both, h("13:00")), h("13:00")) == .normal)
        #expect(kind(board(snap(events: [clase], work: [task("x", h("23:59"))]), h("13:00")), h("13:00")) == .single)
        #expect(kind(board(snap(events: [clase], mails: [mail]), h("13:00")), h("13:00")) == .single)
        #expect(kind(board(snap(events: [clase]), h("13:00")), h("13:00")) == .free)
        var lleno = both
        lleno.events += [ev("g", h("18:00"), h("19:00")), ev("i", h("20:00"), h("21:00"))]
        #expect(kind(board(lleno, h("13:00")), h("13:00")) == .full)
        // Media hora justa, según el reloj que se ve.
        #expect(kind(board(both, h("14:59")), h("14:59")) == .normal)
        #expect(kind(board(both, h("15:00")), h("15:00")) == .due)
        #expect(kind(board(both, h("14:59").addingTimeInterval(59)), h("14:59").addingTimeInterval(59)) == .normal)
    }

    @Test func deNocheYLaMedianoche() {
        let s = snap(events: [ev("m", at("2026-12-24 09:00"), at("2026-12-24 10:00"))], work: [task("x", at("2026-12-24 23:59"))])
        #expect(kind(board(s, h("21:30")), h("21:30")) == .night)
        #expect(kind(board(snap(events: s.events), h("21:30")), h("21:30")) == .nightFree)
        // Pasadas las doce ya es hoy.
        #expect(kind(board(s, at("2026-12-24 00:00")), at("2026-12-24 00:00")) == .single)
        // A diez minutos, aunque sea de otro día.
        let pronto = snap(events: [ev("p", at("2026-12-24 00:05"), at("2026-12-24 01:00"))])
        #expect(kind(board(pronto, h("23:55")), h("23:55")) == .due)
        // Pasado mañana es como no tener nada.
        let far = snap(events: [ev("v", at("2026-12-25 09:00"), at("2026-12-25 10:00"))])
        #expect(board(far, h("13:00")).drawing(now: h("13:00"), calendar: madrid) == TodayDrawing(kind: .free, hasHour: false))
    }

    @Test func conLaTareaEnMarcha() {
        var work = WorkBook()
        work.session = WorkSession(taskID: "x", startedAt: h("13:00"), seconds: 3600)
        let b = board(snap(events: [ev("f", h("15:30"), h("17:00"))], work: [task("x", h("23:59"))]), h("13:10"), work: work)
        #expect(b.drawing(now: h("13:10"), calendar: madrid) == TodayDrawing(kind: .single, isRunning: true))
    }

    @Test func elCambioDeHora() {
        // La noche del 29 de marzo de 2026 no hay de 2 a 3.
        let s = snap(events: [ev("a", at("2026-03-29 03:10"), at("2026-03-29 04:00"), title: "A"), ev("b", at("2026-03-29 09:00"), at("2026-03-29 10:00"))])
        let now = at("2026-03-29 01:50")
        let b = board(s, now)
        #expect(b.next?.countdown == "En 20 min" && kind(b, now) == .due && b.later?.clock == "9:00")
        // La víspera, mañana sigue siendo el 29.
        #expect(board(s, at("2026-03-28 22:00")).tomorrow?.clock == "3:10")
        #expect(kind(board(s, at("2026-03-28 22:00")), at("2026-03-28 22:00")) == .nightFree)
    }

    @Test func elLunesEnDomingo() throws {
        let s = snap(events: [ev("a", at("2026-12-28 09:00"), at("2026-12-28 10:00"), title: "Cálculo"),
                              ev("b", at("2026-12-28 12:00"), at("2026-12-28 13:00"))])
        let sunday = maker.week(input(s, at("2026-12-27 13:00")))
        let monday = try #require(sunday.nextMonday)
        #expect(sunday.days.count == 7 && monday.number == 28 && monday.short == "lun" && monday.items.map(\.id) == ["a"])
        #expect(maker.week(input(s, at("2026-12-26 13:00"))).nextMonday == nil)
        #expect(maker.week(input(snap(), at("2026-12-27 13:00"))).nextMonday == nil)
        let unread = maker.week(input(snap(down: [.calendar: .offline]), at("2026-12-27 13:00"))).nextMonday
        #expect(unread?.isKnown == false && unread?.items.isEmpty == true)
    }

    @Test func avisosCortos() {
        let i = input(snap(), h("13:00"), sending: .unsure(mailID: "m"))
        let w = maker.week(i)
        #expect(w.line == "No sé si ha salido. Míralo en Gmail antes de repetir." && w.shortLine == "No sé si ha salido. Míralo en Gmail.")
        var work = WorkBook()
        work.attempts["m"] = SendAttempt(threadID: "t", at: h("12:00"))
        #expect(maker.week(input(snap(), h("13:00"), work: work)).shortLine == "No sé si ha salido. Míralo en Gmail.")
        let other = maker.week(input(snap(), h("13:00"), sending: .needsPermission(mailID: "m")))
        #expect(other.shortLine == other.line && other.line != nil)
    }

    @Test func turnoDeCaras() {
        let ids = [UUID(), UUID(), UUID()]
        // Sin tocar `doneLessons`: solo se cambia con `setDone`.
        func course(_ n: Int, _ done: Int) -> Course { Course(id: ids[n], name: "C\(n)", totalLessons: 10, doneLessons: done) }
        var work = WorkBook()
        #expect(work.enterCourses([course(0, 0), course(1, 3)]) == .bob)
        let before = work
        #expect(work.enterCourses([course(0, 0), course(1, 3)]) == .bob && work == before)
        #expect(work.enterCourses([course(0, 1), course(1, 3)]) == .pile)
        #expect(work.enterCourses([course(0, 1), course(1, 3)]) == .pile)
        #expect(work.enterCourses([course(0, 2), course(1, 4)]) == .path)
        // Deshacer, traer otro delante o añadir un curso empezado no es marcar.
        #expect(work.enterCourses([course(2, 2), course(1, 4), course(0, 1)]) == .path)
        #expect(work.enterCourses([course(2, 3), course(1, 4), course(0, 1)]) == .bob)
    }

    @Test func elTurnoSeGuardaYNoRompeLoViejo() throws {
        var work = WorkBook()
        _ = work.enterCourses([Course(name: "A", totalLessons: 10)])
        let back = try JSONDecoder().decode(WorkBook.self, from: JSONEncoder().encode(work))
        #expect(back == work)
        #expect(try JSONDecoder().decode(WorkBook.self, from: Data("{}".utf8)).coursesTurn == nil)
        let broken = try JSONDecoder().decode(WorkBook.self, from: Data(#"{"coursesTurn":7,"drafts":{"a":"b"}}"#.utf8))
        #expect(broken.coursesTurn == nil && broken.drafts == ["a": "b"])
    }
}
