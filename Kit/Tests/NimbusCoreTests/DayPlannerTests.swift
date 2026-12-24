import Foundation
import Testing
@testable import NimbusCore

@Suite struct DayPlannerTests {
    @Test func huecosUnenSolapadosYRespetanDisponibles() {
        let s = snap(events: [
            ev("a", h("09:00"), h("11:00")), ev("b", h("10:00"), h("10:30")), ev("c", h("10:45"), h("12:00")),
            ev("libre", h("13:00"), h("14:00"), busy: false), ev("no", h("15:00"), h("16:00"), response: .declined),
            ev("d", h("12:20"), h("12:40")),
        ])
        let p = plan(s, h("07:00"))
        #expect(clocks(p.gaps) == ["8:00-9:00", "12:40-22:00"])
        #expect(p.events.map(\.id) == ["a", "b", "c", "d", "libre"])
    }

    @Test func huecoDeTreintaMinutosJustos() {
        let s = snap(events: [ev("a", h("08:30"), h("09:00")), ev("b", h("09:29"), h("22:00"))])
        #expect(clocks(plan(s, h("08:00")).gaps) == ["8:00-8:30"])
    }

    @Test func elHuecoEmpiezaAhoraYAcabaALas22() {
        #expect(clocks(plan(snap(), h("17:10")).gaps) == ["17:10-22:00"])
        #expect(plan(snap(), h("21:45")).gaps.isEmpty)
        #expect(plan(snap(), h("23:00")).gaps.isEmpty)
    }

    @Test func medianocheTodoElDiaYVariosDias() {
        let s = snap(events: [
            ev("ayer", at("2026-12-22 00:00"), h("00:00"), allDay: true),
            ev("hoy", h("00:00"), at("2026-12-24 00:00"), allDay: true),
            ev("semana", at("2026-12-21 00:00"), at("2026-12-26 00:00"), allDay: true),
            ev("manana", at("2026-12-24 00:00"), at("2026-12-25 00:00"), allDay: true),
            ev("noche", at("2026-12-22 23:00"), h("00:30")),
            ev("tarde", h("21:00"), at("2026-12-24 02:00")),
        ])
        let p = plan(s, h("00:10"))
        #expect(p.allDay.map(\.id) == ["semana", "hoy"])
        #expect(p.events.map(\.id) == ["noche", "tarde"])
        #expect(clocks(p.gaps) == ["8:00-21:00"])
        #expect(p.day == h("00:00"))
    }

    @Test func eventoDeVariosDiasConHoraOcupaTodo() {
        let s = snap(events: [ev("viaje", at("2026-12-22 10:00"), at("2026-12-24 10:00"), title: "Viaje")])
        let p = plan(s, h("12:00"))
        #expect(p.gaps.isEmpty)
        #expect(p.detail == "Ahora, Viaje.")
    }

    @Test func cambioDeHora() {
        // 29 de marzo: a las 2:00 pasan a ser las 3:00. 25 de octubre: la hora de las 2 se repite.
        for day in ["2026-03-29", "2026-10-25"] {
            let p = plan(snap(), at("\(day) 01:00"))
            #expect(clocks(p.gaps) == ["8:00-22:00"])
            #expect(p.gaps.first?.minutes == 14 * 60)
            #expect(p.day == at("\(day) 00:00"))
        }
        let marzo = plan(snap(work: [work("x", at("2026-03-30 12:00"))]), at("2026-03-28 11:30"))
        // 47 h 30 min reales: la hora perdida cuenta.
        #expect(marzo.attention.count == 1)
        let octubre = plan(snap(work: [work("x", at("2026-10-26 12:00"))]), at("2026-10-24 12:30"))
        // 48 h 30 min reales: todavía no entra.
        #expect(octubre.attention.isEmpty)
    }

    @Test func ordenDeLoQueTeNecesita() {
        let s = snap(
            events: [ev("inv", at("2026-12-26 10:00"), at("2026-12-26 11:00"), response: .needsAction)],
            work: [work("en48", at("2026-12-24 20:00")), work("pasada", at("2026-12-20 12:00")), work("hoy", h("23:59"))],
            mails: [mail("m", h("09:00"))])
        let p = plan(s, h("12:00"))
        #expect(p.attention.map(\.id) == ["assignment:hoy", "assignment:pasada", "assignment:en48", "mail:m", "event:inv"])
        #expect(p.attention.map(\.urgency) == p.attention.map(\.urgency).sorted(by: >))
        #expect(p.attention[0].detail == "Cálculo · Vence hoy a las 23:59")
        #expect(p.attention[1].detail == "Cálculo · Venció hace 3 días")
        #expect(p.attention[2].detail == "Cálculo · Vence mañana a las 20:00")
        #expect(p.attention[4].detail == "Sin responder · el sábado a las 10:00")
        #expect(p.headline == "5 cosas te necesitan")
    }

    @Test func entregasQueNoCuentan() {
        let s = snap(work: [
            work("entregada", h("23:00"), state: .turnedIn), work("devuelta", h("23:00"), state: .returned),
            work("sinFecha", nil), work("vieja", at("2026-12-15 23:59")), work("lejana", at("2026-12-26 09:00")),
        ])
        #expect(plan(s, h("12:00")).attention.isEmpty)
        #expect(plan(snap(work: [work("siete", at("2026-12-16 00:10"))]), h("12:00")).attention.count == 1)
    }

    @Test func pasadaDeHoyYMedianoche() {
        let p = plan(snap(work: [work("x", h("10:00"))]), h("12:00"))
        #expect(p.attention.first?.detail == "Cálculo · Venció hoy a las 10:00")
        #expect(p.pose == .needsYou)
        let q = plan(snap(work: [work("x", at("2026-12-24 00:00"))]), h("23:59"))
        #expect(q.attention.first?.urgency == 300)
        #expect(q.pose == .calm)
    }

    @Test func correoQueTeNecesita() {
        var bulk = mail("bulk", h("09:00")); bulk.isBulk = true
        var cc = mail("cc", h("09:00")); cc.isDirect = false
        var mine = mail("mine", h("09:00")); mine.isLastFromMe = true
        var read = mail("read", h("09:00")); read.isUnread = false
        var important = mail("imp", h("09:00")); important.isUnread = false; important.isImportant = true
        let s = snap(mails: [bulk, cc, mine, read, important,
                             mail("viejo", at("2026-12-09 11:00")), mail("limite", at("2026-12-09 12:00")),
                             mail("r1", h("08:00"), address: "No-Reply@classroom.example.com"),
                             mail("r2", h("08:00"), address: "do_not_reply@example.com"),
                             mail("r3", h("08:00"), address: "notifications@example.com")])
        #expect(plan(s, h("12:00")).attention.map(\.id) == ["mail:imp", "mail:limite"])
    }

    @Test func unSoloAvisoPorHiloYPorSerie() {
        let s = snap(
            events: [ev("abc_20261224T090000Z", at("2026-12-24 10:00"), at("2026-12-24 11:00"), response: .needsAction),
                     ev("abc_20261231T090000Z", at("2026-12-31 10:00"), at("2026-12-31 11:00"), response: .needsAction),
                     ev("pasada", h("08:00"), h("09:00"), response: .needsAction),
                     ev("curso", at("2026-12-24 10:00"), at("2026-12-24 11:00"), response: .needsAction, source: .coursera)],
            mails: [mail("1", h("08:00"), thread: "t"), mail("2", h("09:00"), thread: "t")])
        #expect(plan(s, h("12:00")).attention.map(\.id) == ["mail:2", "event:abc_20261224T090000Z"])
    }

    @Test func siguiente() {
        let s = snap(events: [ev("enCurso", h("11:00"), h("13:00")), ev("dia", h("00:00"), at("2026-12-24 00:00"), allDay: true),
                              ev("no", h("12:30"), h("13:00"), response: .declined), ev("manana", at("2026-12-24 09:00"), at("2026-12-24 10:00"))])
        #expect(plan(s, h("12:00")).next?.id == "manana")
    }

    @Test func frases() {
        let fisica = ev("f", h("15:30"), h("17:00"), title: "Física")
        let dos = plan(snap(events: [fisica], mails: [mail("a", h("09:00")), mail("b", h("09:00"))]), h("12:00"))
        #expect(dos.headline == "2 cosas te necesitan")
        #expect(dos.detail == "Luego, Física a las 15:30.")
        let una = plan(snap(mails: [mail("a", h("09:00"))]), h("12:00"))
        #expect(una.headline == "1 cosa te necesita")
        #expect(una.detail == "Hoy no tienes nada más en el calendario.")
        let nada = plan(snap(events: [ev("x", h("18:00"), h("19:00"))]), h("12:00"))
        #expect(nada.headline == "Nada te necesita")
        #expect(nada.detail == "Libre hasta las 18:00.")
        #expect(plan(snap(), h("12:00")).detail == "Libre el resto del día.")
        #expect(plan(snap(events: [fisica]), h("16:00")).detail == "Ahora, Física hasta las 17:00.")
        #expect(plan(snap(events: [ev("x", h("13:00"), h("14:00"))]), h("00:30")).detail == "Libre hasta las 13:00.")
        #expect(plan(snap(events: [ev("x", h("01:30"), h("02:00"))]), h("00:30")).detail == "Libre hasta la 1:30.")
    }

    @Test func fuentesCaidas() {
        let una = plan(snap(down: [.classroom: .offline]), h("12:00"))
        #expect(una.headline == "Me falta algo por leer")
        #expect(una.detail == "No he podido leer Classroom.")
        #expect(una.pose == .calm)
        let dos = plan(snap(mails: [mail("a", h("09:00"))], down: [.classroom: .needsReconnect, .calendar: .failed("x")]), h("12:00"))
        #expect(dos.headline == "1 cosa te necesita")
        #expect(dos.detail == "No he podido leer Calendar ni Classroom.")
        #expect(dos.gaps.isEmpty)
        let todas = plan(snap(work: [work("x", h("23:00"))], down: [.calendar: .offline, .classroom: .offline, .gmail: .offline]), h("12:00"))
        #expect(todas.pose == .offline)
        #expect(todas.detail == "No he podido leer Calendar, Classroom ni Gmail.")
        let vacio = plan(Snapshot(generatedAt: h("08:00")), h("12:00"))
        #expect(vacio.headline == "Sin conectar")
        #expect(vacio.detail == "Conecta Google para ver tu día.")
        #expect(vacio.pose == .offline && vacio.gaps.isEmpty)
        #expect(plan(snap(down: [.gmail: .missingPermission]), h("12:00")).detail == "No he podido leer Gmail.")
    }

    @Test func sugerenciaDeCurso() {
        let paused = Course(name: "p", totalLessons: 5, minutesPerLesson: 10, isPaused: true)
        let done = Course(name: "d", totalLessons: 5, doneLessons: 5, minutesPerLesson: 10)
        let long = Course(name: "l", totalLessons: 5, minutesPerLesson: 90)
        let good = Course(name: "g", totalLessons: 5, minutesPerLesson: 35)
        let courses = [paused, done, long, good]
        let s = snap(events: [ev("f", h("13:00"), h("14:00"))])
        #expect(plan(s, h("12:00"), courses: courses).suggestion?.courseID == good.id)
        #expect(plan(s, h("12:30"), courses: courses).suggestion == nil)
        #expect(plan(s, h("07:00"), courses: courses).suggestion == nil)
        #expect(plan(s, h("13:30"), courses: courses).suggestion == nil)
        #expect(plan(snap(work: [work("x", h("23:00"))]), h("12:00"), courses: courses).suggestion == nil)
        #expect(plan(snap(work: [work("x", h("23:00"), state: .turnedIn)]), h("12:00"), courses: courses).suggestion != nil)
        #expect(plan(snap(down: [.classroom: .offline]), h("12:00"), courses: courses).suggestion == nil)
        #expect(plan(snap(down: [.calendar: .offline]), h("12:00"), courses: courses).suggestion == nil)
    }

    @Test func datosDeEjemplo() {
        for hour in ["00:30", "09:30", "12:00", "23:30"] {
            let s = SampleData.snapshot(now: h(hour), calendar: madrid)
            #expect(s.isSample && s.statuses.values.allSatisfy { $0.state == .ok })
            #expect(!plan(s, h(hour), courses: SampleData.courses(now: h("12:00"), calendar: madrid)).attention.isEmpty)
        }
        let p = plan(SampleData.snapshot(now: h("12:00"), calendar: madrid), h("12:00"))
        // Dos entregas cerca, los correos de García y Secretaría y la invitación al grupo. El de Ruiz ya está leído.
        #expect(p.headline == "5 cosas te necesitan" && p.detail == "Luego, Física a las 15:30.")
        #expect(SampleData.courses(now: h("12:00"), calendar: madrid).map(\.id) == SampleData.courses(now: h("12:00"), calendar: madrid).map(\.id))
    }
}
