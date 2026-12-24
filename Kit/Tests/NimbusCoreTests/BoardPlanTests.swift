import Foundation
import Testing
@testable import NimbusCore

@Suite struct BoardPlanTests {
    private func clocks(_ p: WeekPlan) -> [String] {
        p.blocks.map { "\($0.taskID) \(madrid.component(.day, from: $0.start)) \(SpanishText.clock($0.start, madrid))-\(SpanishText.clock($0.end, madrid))" }
    }

    @Test func elDiaDelPrototipo() {
        let p = maker.plan(sample())
        #expect(p.unplaced.isEmpty)
        #expect(clocks(p) == ["sample-hoja 23 13:15-14:45", "sample-informe 24 9:00-11:00", "sample-ensayo 25 14:30-17:30"])
    }

    @Test func hoyDesdeElProximoCuartoYSoloDeNueveANueve() {
        let s = snap(work: [task("x", at("2026-12-28 23:59"))])
        #expect(clocks(maker.plan(input(s, h("10:01")))) == ["x 23 10:15-11:15"])
        #expect(clocks(maker.plan(input(s, h("10:00")))) == ["x 23 10:00-11:00"])
        #expect(clocks(maker.plan(input(s, h("06:00")))) == ["x 23 9:00-10:00"])
        #expect(clocks(maker.plan(input(s, h("20:30")))) == ["x 24 9:00-10:00"])
    }

    @Test func antesDelPlazoOSeDice() {
        let s = snap(work: [task("x", h("13:30"), title: "Corta"), task("y", h("09:00"), title: "Vencida"), task("z", h("23:59"), title: "Larga")])
        let p = maker.plan(input(s, h("13:00"), work: minutes(["z": 600])))
        #expect(p.blocks.isEmpty && p.unplaced == ["Corta", "Larga"], "lo vencido no se planifica")
    }

    @Test func sinPisarNadaNiAmontonar() {
        let s = snap(events: [ev("a", h("09:00"), h("12:00")), ev("b", h("12:30"), h("20:50")), ev("dia", h("00:00"), at("2026-12-24 00:00"), allDay: true)],
                     work: [task("x", at("2026-12-28 23:59")), task("y", at("2026-12-28 23:59"))])
        #expect(clocks(maker.plan(input(s, h("08:00")))) == ["x 24 9:00-10:00", "y 25 9:00-10:00"])
    }

    @Test func dosElMismoDiaSiNoQuedaOtra() {
        let s = snap(work: [task("x", h("23:00")), task("y", h("23:00"))])
        #expect(clocks(maker.plan(input(s, h("09:00")))) == ["x 23 9:00-10:00", "y 23 10:30-11:30"])
    }

    @Test func sinAireSiNoCabeDeOtraForma() {
        let s = snap(events: [ev("a", h("09:00"), h("19:00")), ev("b", h("20:00"), h("21:00"))], work: [task("x", h("23:59"))])
        #expect(clocks(maker.plan(input(s, h("08:00")))) == ["x 23 19:00-20:00"])
    }

    @Test func respetaReservasSesionYCorreos() {
        var w = WorkBook()
        w.reserved = [WorkBlock(id: "r", taskID: "ya", title: "ya", start: h("09:00"), end: h("12:00"))]
        let s = snap(work: [task("ya", h("23:00")), task("x", h("23:00"))], mails: [letter("m", "¿Quedamos hoy a las 12:30?", h("08:00"))])
        let p = maker.plan(input(s, h("08:00"), work: w))
        #expect(clocks(p) == ["x 23 14:00-15:00"], "la reservada no se repite y la cita pedida también ocupa")
        var running = WorkBook()
        running.session = WorkSession(taskID: "x", startedAt: h("10:00"), seconds: 3600)
        #expect(clocks(maker.plan(input(snap(work: [task("y", h("23:00"))]), h("10:00"), work: running))) == ["y 23 11:30-12:30"])
    }

    @Test func sinCalendarNoSeProponeNada() {
        let s = snap(work: [task("x", h("23:00"))], down: [.calendar: .offline])
        #expect(maker.plan(input(s, h("09:00"))) == WeekPlan())
        #expect(maker.answer(.plan, input(s, h("09:00"))).text == "No he podido leer Calendar.")
    }

    @Test func duraciones() {
        let s = snap(work: [task("x", nil)])
        #expect(clocks(maker.plan(input(s, h("09:00"), work: minutes(["x": 50])))) == ["x 23 9:00-10:00"])
        var w = minutes(["x": 90]); w.left = ["x": 20 * 60]
        #expect(clocks(maker.plan(input(s, h("09:00"), work: w))) == ["x 23 9:00-9:30"])
        #expect(maker.plan(input(s, h("09:00"), work: minutes(["x": 100_000]))).unplaced == ["x"])
    }
}
