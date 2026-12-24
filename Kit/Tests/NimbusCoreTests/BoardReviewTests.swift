import Foundation
import Testing
@testable import NimbusCore

/// Frases que afirmaban de más y reglas en los bordes.
@Suite struct BoardReviewTests {
    private func cards(_ i: BoardInput) -> [WaitingCard] { maker.waitingCards(BoardFacts(i)) }

    /// Calendar se lee hasta 15 días por delante: más allá no se sabe si choca.
    @Test func masAllaDeLoLeidoNoSeDiceQueNoChoca() throws {
        func detail(_ day: String) -> (card: String?, options: Int?) {
            let s = snap(mails: [letter("m", "¿Te viene bien el \(day) a las 16:00?", h("09:00"))])
            let i = input(s, h("13:00"))
            return (cards(i).first?.detail, maker.reply(to: "m", i)?.options.count)
        }
        #expect(detail("6 de enero").card == "No choca con tu calendario.")
        #expect(detail("6 de enero").options == 1)
        #expect(detail("7 de enero").card == "Aún no he leído ese día de tu calendario.")
        #expect(detail("20 de febrero").card == "Aún no he leído ese día de tu calendario.")
        #expect(detail("20 de febrero").options == 0)
    }

    @Test func conUnCalendarioSinLeerNoSeAseguraNada() throws {
        let down: [Source: SourceStatus.State] = [.calendar: .partial("No he podido leer uno de tus calendarios.")]
        let mail = letter("m", "¿Te viene bien el jueves a las 16:00?", h("09:00"))
        let free = input(snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física")], work: [task("x", h("23:59"))], mails: [mail], down: down), h("13:00"))
        #expect(cards(free).first?.detail == "No he podido leer todo tu calendario.")
        #expect(maker.reply(to: "m", free)?.options.isEmpty == true)
        #expect(maker.today(free).task?.lines == ["Para hoy a las 23:59."], "«tienes 2 h 30 min» no se sabe")
        // Lo que sí se ve sigue contando.
        let clash = input(snap(events: [ev("g", at("2026-12-24 16:00"), at("2026-12-24 17:00"), title: "Física")], mails: [mail], down: down), h("13:00"))
        #expect(cards(clash).first?.detail == "Choca con Física.")
        let soon = input(snap(events: [ev("f", h("13:20"), h("14:00"))], work: [task("x", h("23:59"))], down: down), h("13:00"))
        #expect(maker.today(soon).task?.startSeconds == 20 * 60)
    }

    @Test func conDatosViejosNoSeAseguraNada() {
        var i = input(snap(mails: [letter("m", "¿Te viene bien el jueves a las 16:00?", h("09:00"))]), h("13:00"))
        for s in Snapshot.readSources { i.snapshot.statuses[s]?.lastSuccess = at("2026-12-22 22:10") }
        #expect(cards(i).first?.detail != "No choca con tu calendario.")
        i.snapshot.mails = []
        i.plan.attention = []
        #expect(maker.today(i).empty == "Lo último que he leído es de ayer a las 22:10.")
        #expect(maker.answer(.now, i).text != "Descansa.")
        #expect(maker.week(i).days.allSatisfy { !$0.isKnown })
        // El ejemplo no envejece.
        i.snapshot.isSample = true
        #expect(maker.today(i).empty == "No queda nada pendiente.")
    }

    @Test func conAlgoAplazadoNoSeDiceQueNoQuedaNada() {
        var w = WorkBook()
        w.snoozed = ["m": h("16:00")]
        let i = input(snap(mails: [letter("m", "Una pregunta", h("09:00"))]), h("13:00"), work: w)
        #expect(maker.today(i).empty == "No queda nada para ahora.")
        #expect(maker.answer(.now, i).detail?.contains("No queda nada pendiente") == false)
    }

    /// Domingo por la tarde: todo lo que se propone cae ya en la semana siguiente.
    @Test func loQueCaeFueraDeLaSemanaALaVistaSeDice() {
        let now = at("2026-12-27 21:30")
        let s = snap(work: [task("x", at("2026-12-29 23:59")), task("y", at("2027-01-05 23:59"))])
        var i = input(s, now)
        i.proposal = maker.plan(i)
        #expect(i.proposal?.blocks.count == 2)
        #expect(maker.week(i).days.flatMap(\.items).allSatisfy { $0.kind != .proposed })
        #expect(maker.week(i).line == "Cabe todo, en la semana que viene.")
        // Repartido entre las dos.
        let friday = at("2026-12-25 20:00")
        let many = snap(work: (1...4).map { task("t\($0)", at("2026-12-30 23:59")) })
        var j = input(many, friday)
        j.proposal = maker.plan(j)
        #expect(maker.week(j).line == "Cabe todo, y algo cae en la semana que viene.")
    }

    @Test func elDiaDeLaSemanaQueVieneNoSeConfundeConElDeEsta() {
        // Todo ocupado hasta el jueves de la semana siguiente.
        let busy = (0...7).map { n in ev("e\(n)", h("08:00").addingTimeInterval(Double(n) * 86400), h("21:30").addingTimeInterval(Double(n) * 86400)) }
        let i = input(snap(events: busy, work: [task("x", at("2027-01-01 23:59"))]), h("13:00"))
        #expect(maker.plan(i).blocks.first.map { madrid.component(.day, from: $0.start) } == 31)
        #expect(maker.answer(.plan, i).stones.map(\.bottom) == ["31/12"])
    }

    /// Una respuesta que quizá ha salido se sigue viendo aunque la app se haya cerrado o se conteste a otra persona.
    @Test func cadaDudaTieneSuTarjeta() {
        var w = WorkBook()
        w.attempts = ["m": SendAttempt(threadID: "m", at: h("10:00")), "ido": SendAttempt(threadID: "ido", at: h("11:00"))]
        let s = snap(mails: [letter("m", "Tutoría", h("09:00")), letter("n", "Otra cosa", h("08:00"))])
        let i = input(s, h("13:00"), work: w)
        #expect(cards(i).map(\.id) == ["send:m", "send:ido", "mail:n"])
        #expect(cards(i).map(\.title) == ["No sé si ha salido la respuesta a García", "No sé si ha salido la respuesta", "Otra cosa"])
        #expect(cards(i).first?.canDismiss == true)
        #expect(maker.week(i).line == "No sé si ha salido una respuesta. Míralo en Gmail antes de repetir.")
        // La que está en marcha no sale dos veces.
        #expect(cards(input(s, h("13:00"), work: w, sending: .sending(mailID: "m"))).map(\.id) == ["send:m", "send:ido", "mail:n"])
    }

    @Test func unCuadernoDeAntesSeLee() throws {
        let old = #"{"drafts":{"m":"Vale."},"done":{}}"#
        let book = try JSONDecoder().decode(WorkBook.self, from: Data(old.utf8))
        #expect(book.drafts == ["m": "Vale."] && book.attempts.isEmpty)
    }

    @Test func siLaRespuestaVaAOtroSitioSeDice() throws {
        var mail = letter("m", "Tutoría", h("09:00"))
        #expect(maker.reply(to: "m", input(snap(mails: [mail]), h("13:00")))?.detour == nil)
        mail.replyTo = ["otra@evil.example"]
        let draft = try #require(maker.reply(to: "m", input(snap(mails: [mail]), h("13:00"))))
        #expect(draft.to == "otra@evil.example" && draft.detour?.contains("otra@evil.example") == true)
        #expect(draft.opening == "Hola, García:")
    }

    @Test func laPropuestaDejaDeValer() {
        let base = snap(work: [task("x", at("2026-12-24 23:59")), task("y", at("2026-12-26 23:59"))])
        let now = h("13:00")
        let p = maker.plan(input(base, now))
        #expect(p.blocks.count == 2 && maker.stillFits(p, input(base, now)))
        let first = p.blocks[0]
        func fits(_ s: Snapshot, _ now: Date = now, _ w: WorkBook = WorkBook()) -> Bool { maker.stillFits(p, input(s, now, work: w)) }
        #expect(!fits(base, first.start.addingTimeInterval(1)), "ya ha pasado")
        var s = base
        s.events = [ev("e", first.start.addingTimeInterval(600), first.end)]
        #expect(!fits(s), "pisa algo nuevo")
        s.events = [ev("e", first.end, first.end.addingTimeInterval(3600))]
        #expect(fits(s), "justo después cabe")
        s = base; s.assignments[0].state = .turnedIn
        #expect(!fits(s), "ya está entregada")
        s = base; s.assignments[0].due = first.end.addingTimeInterval(-60)
        #expect(!fits(s), "han adelantado el plazo")
        var w = WorkBook(); w.done = ["y": now]
        #expect(!fits(base, now, w))
        w = WorkBook(); w.reserved = [WorkBlock(id: "r", taskID: "z", title: "Z", start: first.start, end: first.end)]
        s = base; s.assignments.append(task("z", at("2026-12-28 23:59")))
        #expect(!fits(s, now, w), "pisa otra reserva")
        // Sin poder leer, lo que ya se sabía basta para no tirarla.
        #expect(fits(snap(down: [.calendar: .offline, .classroom: .offline])))
    }

    @Test func cadaTareaEmpiezaConLoSuyo() {
        let course = Course(name: "Álgebra", totalLessons: 10, minutesPerLesson: 35)
        var w = WorkBook()
        w.minutes = ["a": 90]; w.left = ["b": 600]
        let i = input(snap(events: [ev("e", h("13:05"), h("14:00"))], work: [task("a", nil), task("b", nil), task("c", nil)]), h("13:00"), work: w, courses: [course])
        #expect(maker.startSeconds("a", i) == 5400 && maker.startSeconds("b", i) == 600)
        #expect(maker.startSeconds("c", i) == 15 * 60, "nunca menos de un cuarto de hora")
        #expect(maker.startSeconds("course:\(course.id.uuidString)", i) == 35 * 60)
    }

    /// Justo después de medianoche, con lo leído ayer: el último día aún no se conoce.
    @Test func noSePlaneaEnUnDiaSinLeer() {
        let midnight = at("2026-12-24 00:10")
        let busy = (0..<14).map { n in ev("e\(n)", at("2026-12-24 08:00").addingTimeInterval(Double(n) * 86400), at("2026-12-24 21:30").addingTimeInterval(Double(n) * 86400)) }
        var i = input(snap(events: busy, work: [task("x", at("2027-01-20 23:59"))]), midnight)
        #expect(maker.plan(i).blocks.count == 1)
        i.snapshot.statuses[.calendar]?.lastSuccess = at("2026-12-23 23:55")
        #expect(maker.plan(i).blocks.isEmpty)
    }

    @Test func sinPlanSeDicePorQue() {
        let now = h("13:00")
        func said(_ s: Snapshot) -> String { let i = input(s, now); return BoardMaker.noPlan(maker.plan(i), i) }
        #expect(said(snap()) == "No hay nada que planificar.")
        #expect(said(snap(down: [.calendar: .offline])) == "No he podido leer Calendar.")
        #expect(said(snap(down: [.classroom: .offline])) == "No he podido leer Classroom.")
        #expect(said(snap(down: [.classroom: .partial("Falta una clase.")])) == "No veo entregas que planificar.")
        #expect(said(snap(work: [task("x", h("13:20"))])) == "No he encontrado hueco antes de los plazos.")
        var i = input(snap(), now)
        i.snapshot.statuses[.classroom]?.lastSuccess = h("08:00")
        #expect(BoardMaker.noPlan(WeekPlan(), i) == "Lo último que he leído es de hoy a las 8:00.")
    }
}
