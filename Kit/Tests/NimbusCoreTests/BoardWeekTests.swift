import Foundation
import Testing
@testable import NimbusCore

@Suite struct BoardWeekTests {
    @Test func laSemanaDelPrototipo() throws {
        let w = maker.week(sample())
        #expect(w.days.count == 7 && w.days.map(\.short) == ["lun", "mar", "mié", "jue", "vie", "sáb", "dom"])
        #expect(w.days.map(\.number) == [21, 22, 23, 24, 25, 26, 27])
        #expect(w.days[2].isToday && w.days[1].isPast && !w.days[2].isPast && w.days.allSatisfy(\.isKnown))
        #expect(w.days.prefix(5).allSatisfy { !$0.items.isEmpty }, "la semana entera tiene algo")
        let wed = w.days[2].items
        #expect(wed.map(\.short) == ["Cálculo", "Física", "Entrenamiento"])
        #expect(wed[0].isPast && !wed[1].isPast)
        #expect(wed[1].phrase == "Física, hoy de 15:30 a 17:00. Aula 12." && wed[1].from == 930 && wed[1].to == 1020)
        let thu = w.days[3].items
        let asked = try #require(thu.first { $0.kind == .asked }), group = try #require(thu.first { $0.short == "Grupo" })
        #expect(asked.title == "¿García?" && asked.tone == .pink && asked.needsAnswer && asked.clashes && asked.reference == "sample-mail")
        #expect(asked.phrase == "García te pregunta por mañana a las 16:00." && asked.from == 960 && asked.to == 1020)
        #expect(group.clashes && group.needsAnswer && group.tone == .cream)
        #expect(thu.filter(\.clashes).count == 2)
        #expect(w.days[4].items.map(\.short) == ["Cálculo", "Laboratorio"])
        let birthday = try #require(w.days[5].items.first)
        #expect(birthday.isAllDay && birthday.short == "Cumpleaños" && birthday.phrase == "Cumpleaños de Sam, el sábado.")
        #expect(w.days[2].dues.map(\.short) == ["Vence el tema 7"] && w.days[3].dues.map(\.short) == ["Vence el informe"])
        #expect(w.days[6].dues.map(\.short) == ["Vence el ensayo"])
        #expect(w.days[3].dues[0].phrase == "Informe de laboratorio, para mañana a las 23:59.")
        #expect(w.canPlan && !w.hasReservations && !w.isProposing && w.line == nil && w.planTones.count == 3)
    }

    @Test func nombresCortos() {
        #expect(BoardText.short("Grupo de estudio") == "Grupo")
        #expect(BoardText.short("Laboratorio de Física") == "Laboratorio")
        #expect(BoardText.short("Tutoría con García") == "Tutoría")
        #expect(BoardText.short("Entrenamiento") == "Entrenamiento")
        #expect(BoardText.short("Otorrinolaringología") == "Otorrinolarin…")
        #expect(BoardText.shortWork("Problemas del tema 7") == "Tema 7")
        #expect(BoardText.shortWork("Sistema 3 de ecuaciones") == "Sistema 3")
        #expect(BoardText.shortWork("Informe de laboratorio") == "Informe")
        #expect(BoardText.shortWork("Ensayo sobre la Ilustración") == "Ensayo")
        #expect(BoardText.shortWork("Práctica 3 de Redes") == "Práctica 3")
        #expect(BoardText.shortWork("Lee las páginas 4 a 9 antes de clase") == "Lee")
        #expect(BoardText.person("Prof. Ana García") == "Ana" && BoardText.person("García López, Ana") == "Ana")
        #expect(BoardText.person("x@example.com") == "" && BoardText.person("Secretaría de la Facultad") == "Secretaría")
    }

    @Test func eventosQueCruzanLaMedianoche() {
        let s = snap(events: [ev("g", h("22:00"), at("2026-12-24 02:00"), title: "Guardia"),
                              ev("v", h("18:00"), at("2026-12-25 12:00"), title: "Viaje"),
                              ev("d", at("2026-12-22 00:00"), at("2026-12-24 00:00"), title: "Feria", allDay: true)])
        let d = maker.week(input(s, h("13:00"))).days
        let guard2 = d[2].items.first { $0.id == "g" }, guard3 = d[3].items.first { $0.id == "g" }
        #expect(guard2?.from == 1320 && guard2?.to == 1440 && guard3?.from == 0 && guard3?.to == 120)
        #expect(guard2?.phrase == "Guardia, hoy de 22:00 a 2:00.")
        #expect(d[4].items.first { $0.id == "v" }?.to == 720)
        #expect(d[2].items.first { $0.id == "v" }?.phrase == "Viaje, desde hoy a las 18:00 hasta el viernes a las 12:00.")
        #expect(d[1].items.map(\.id) == ["d"] && d[2].items.contains { $0.id == "d" } && !d[3].items.contains { $0.id == "d" }, "el fin es exclusivo")
    }

    @Test func rechazadosDisponiblesYSolapes() {
        let s = snap(events: [ev("a", h("10:00"), h("11:00")), ev("b", h("10:30"), h("11:30")), ev("c", h("11:30"), h("12:00")),
                              ev("no", h("10:00"), h("12:00"), response: .declined), ev("libre", h("10:00"), h("12:00"), busy: false)])
        let items = maker.week(input(s, h("13:00"))).days[2].items
        #expect(items.map(\.id) == ["a", "libre", "b", "c"])
        #expect(items.filter(\.clashes).map(\.id) == ["a", "b"])
    }

    @Test func semanasQueCruzanDeMesYDeAno() {
        let month = maker.week(input(snap(), at("2026-10-01 12:00")))
        #expect(month.days.map(\.number) == [28, 29, 30, 1, 2, 3, 4])
        let year = maker.week(input(snap(), at("2027-01-01 12:00")))
        #expect(year.days.map(\.number) == [28, 29, 30, 31, 1, 2, 3] && year.days[4].isToday)
        let sunday = maker.week(input(snap(), at("2026-12-27 23:59")))
        #expect(sunday.days[6].isToday && sunday.days[0].number == 21)
    }

    @Test func cambioDeHora() {
        // El 28 de marzo de 2027 los relojes saltan de las 2:00 a las 3:00.
        let s = snap(events: [ev("n", at("2027-03-28 01:30"), at("2027-03-28 03:30")), ev("t", at("2027-03-28 18:00"), at("2027-03-28 19:00"))])
        let d = maker.week(input(s, at("2027-03-28 12:00"))).days
        #expect(d.map(\.number) == [22, 23, 24, 25, 26, 27, 28])
        #expect(d[6].items.map(\.from) == [90, 1080] && d[6].items.map(\.to) == [210, 1140])
        // El 31 de octubre de 2027 se repite la hora de las 2:00.
        let back = maker.week(input(snap(), at("2027-10-31 12:00")))
        #expect(back.days.map(\.number) == [25, 26, 27, 28, 29, 30, 31])
    }

    @Test func sinCalendarNoHayDiasLibres() {
        for state in [SourceStatus.State.offline, .partial("No he podido leer uno de tus calendarios."), .needsReconnect] {
            let w = maker.week(input(snap(down: [.calendar: state]), h("13:00")))
            #expect(w.days.allSatisfy { !$0.isKnown })
        }
        let down = maker.week(input(snap(work: [task("x", h("23:00"))], down: [.calendar: .offline]), h("13:00")))
        #expect(!down.canPlan && down.line == "No he podido leer Calendar." && down.days[2].dues.count == 1)
    }

    @Test func propuestaYReservas() {
        let base = sample()
        var i = base
        i.proposal = maker.plan(base)
        let w = maker.week(i)
        #expect(w.isProposing && !w.canPlan && w.line == "Cabe todo.")
        #expect(w.days.flatMap(\.items).filter { $0.kind == .proposed }.count == 3)
        i.proposal = nil
        i.work.reserved = maker.plan(base).blocks
        let r = maker.week(i)
        #expect(r.hasReservations && !r.canPlan && r.days.flatMap(\.items).filter { $0.kind == .reserved }.count == 3)
        #expect(r.days.flatMap(\.items).filter { $0.kind == .reserved }.allSatisfy { $0.reference != nil && !$0.clashes })
        // Lo entregado o hecho se lleva su reserva.
        i.work.done = Dictionary(uniqueKeysWithValues: i.work.reserved.map { ($0.taskID, i.now) })
        #expect(!maker.week(i).hasReservations)
    }

    @Test func lineaCuandoNoCabeTodo() {
        var i = input(snap(work: [task("x", at("2026-12-25 23:00"))]), h("13:00"))
        i.proposal = WeekPlan(blocks: [WorkBlock(id: "p", taskID: "x", title: "x", start: h("15:00"), end: h("16:00")),
                                       WorkBlock(id: "q", taskID: "y", title: "y", start: at("2026-12-25 15:00"), end: at("2026-12-25 16:00"))], unplaced: ["z"])
        #expect(maker.week(i).line == "No cabe todo. Solo hoy y el viernes.")
        i.proposal = WeekPlan(unplaced: ["z"])
        #expect(maker.week(i).line == "No encuentro hueco antes del plazo." && !maker.week(i).isProposing)
        i.sending = .unsure(mailID: "a")
        #expect(maker.week(i).line == "No sé si ha salido. Míralo en Gmail antes de repetir.")
    }
}

@Suite struct BoardAssistantReviewTests {
    @Test func unRatoParaUnEventoTambienSeVe() {
        var work = WorkBook()
        work.reserved = [WorkBlock(id: "b", taskID: "event:x", title: "Preparar la tutoría", start: h("17:30"), end: h("18:30"))]
        let week = maker.week(input(snap(events: [ev("x", h("19:00"), h("20:00"), title: "Tutoría")]), h("13:05"), work: work))
        #expect(week.hasReservations)
    }

    @Test func laFraseDelSaludo() {
        let now = h("13:05")
        func say(_ title: String, _ due: Date?) -> String { flat(BoardMaker.dueSentence(task("a", due, title: title), now: now, calendar: madrid)) }
        #expect(say("Problemas del tema 7", h("23:59")) == "El tema 7 se entrega hoy.")
        #expect(say("Ensayo sobre la Ilustración", nil) == "El ensayo no tiene fecha.")
        #expect(say("Informe de laboratorio", h("09:00")) == "El informe venció hoy.")
        #expect(say("Lee las páginas 4 a 9 antes de clase", h("23:59")).contains("Lee las páginas 4 a 9 antes de clase"))
    }
}
