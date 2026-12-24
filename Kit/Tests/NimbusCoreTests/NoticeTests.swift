import Foundation
import Testing
@testable import NimbusCore

@Suite struct NoticeTests {
    let decider = NoticeDecider()

    func next(_ s: Snapshot, _ now: Date, settings: AppSettings = AppSettings(), shown: Set<String> = [], last: Date? = nil) -> Notice? {
        let p = DayPlanner().plan(s, settings: settings, now: now, calendar: madrid)
        return decider.next(plan: p, snapshot: s, settings: settings, shown: shown, lastShown: last, now: now, calendar: madrid)
    }
    var fisica: Snapshot { snap(events: [ev("f", h("15:30"), h("17:00"), title: "Física")]) }

    @Test func salirEntre1Y10Minutos() {
        let n = next(fisica, h("15:20"))
        #expect(n?.kind == .leaveSoon && n?.title == "Sal en 10 minutos" && n?.detail == "Física empieza a las 15:30." && n?.side == "15:20")
        #expect(n?.actionTitle == nil && n?.action == nil, "no hay nada que decidir")
        #expect(next(fisica, h("15:29"))?.title == "Sal en 1 minuto")
        #expect(next(fisica, h("15:19")) == nil)
        #expect(next(fisica, h("15:30")) == nil)
    }

    @Test func enLineaLaFraseNoRepiteEmpieza() {
        var call = ev("t", h("15:30"), h("17:00"), title: "Tutoría")
        call.location = "https://zoom.us/j/1"
        let n = next(snap(events: [call]), h("15:22"))
        #expect(n?.title == "Empieza en 8 minutos" && n?.detail == "Tutoría, a las 15:30.")
    }

    @Test func salirSeSaltaLosDiezMinutosYNoSeRepite() {
        let n = next(fisica, h("15:22"), last: h("15:21"))
        #expect(n?.kind == .leaveSoon)
        #expect(next(fisica, h("15:25"), shown: [n!.id]) == nil)
    }

    @Test func salirNoCuentaDisponiblesRechazadosNiCoursera() {
        let s = snap(events: [ev("a", h("15:30"), h("16:00"), busy: false), ev("b", h("15:30"), h("16:00"), response: .declined),
                              ev("c", h("15:30"), h("16:00"), source: .coursera), ev("d", h("15:30"), h("16:00"), allDay: true)])
        #expect(next(s, h("15:25")) == nil)
    }

    @Test func salirCruzandoMedianoche() {
        var st = AppSettings(); st.quietFrom = 0; st.quietTo = 0
        let s = snap(events: [ev("n", at("2026-12-24 00:05"), at("2026-12-24 01:00"))])
        #expect(next(s, h("23:57"), settings: st)?.kind == .leaveSoon)
    }

    @Test func entregaPorLaMananaYTresHorasAntes() {
        let s = snap(work: [work("Hoja", h("23:59"))])
        #expect(next(s, h("07:45")) == nil)
        let m = next(s, h("09:00"))
        #expect(m?.id.hasSuffix(":morning") == true && m?.title == "Entrega a las 23:59" && m?.side == "Hoy")
        #expect(m?.detail == "Hoja, de Cálculo.")
        #expect(next(s, h("10:00"), shown: [m!.id]) == nil)
        #expect(next(s, h("15:00")) == nil)
        let t = next(s, h("20:59"), shown: [m!.id])
        #expect(t?.id.hasSuffix(":3h") == true && t?.face == .hurry)
        #expect(next(s, h("21:30"), shown: [m!.id, t!.id]) == nil)
        #expect(next(snap(work: [work("Hoja", h("23:59"), state: .turnedIn)]), h("09:00")) == nil)
    }

    @Test func entregaConClassroomCaidoNoAfirma() {
        let s = snap(work: [work("Hoja", h("23:59"))], down: [.classroom: .offline])
        #expect(next(s, h("09:00"))?.detail == "Hoja: no he podido comprobar si ya está.")
    }

    @Test func diezMinutosEntreAvisos() {
        let s = snap(work: [work("Hoja", h("23:59"))])
        #expect(next(s, h("09:00"), last: h("08:51")) == nil)
        #expect(next(s, h("09:00"), last: h("08:50")) != nil)
    }

    @Test func soloElCorreoMasReciente() {
        let s = snap(mails: [mail("viejo", h("08:00"), from: "Otra"), mail("nuevo", h("09:00"))])
        let n = next(s, h("10:00"))
        #expect(n?.kind == .mail && n?.title == "García")
        #expect(next(s, h("10:30"), shown: [n!.id]) == nil)
        #expect(next(snap(mails: [mail("ayer", at("2026-12-22 09:00"))]), h("10:00")) == nil)
    }

    @Test func cursoUnaVezAlDia() {
        var st = AppSettings()
        st.courses = [Course(name: "Álgebra", totalLessons: 20, doneLessons: 13)]
        let n = next(snap(), h("10:00"), settings: st)
        #expect(n?.kind == .course && n?.title == "Te cabe la lección 14" && n?.detail == "Álgebra, unos 35 min.")
        #expect(next(snap(), h("18:00"), settings: st, shown: [n!.id]) == nil)
        let tomorrow = decider.next(plan: DayPlanner().plan(snap(), settings: st, now: at("2026-12-24 10:00"), calendar: madrid),
                                    snapshot: snap(), settings: st, shown: [n!.id], lastShown: nil, now: at("2026-12-24 10:00"), calendar: madrid)
        #expect(tomorrow?.kind == .course)
    }

    @Test func reconectarUnaVez() {
        let s = snap(down: [.calendar: .needsReconnect, .classroom: .needsReconnect, .gmail: .needsReconnect])
        let n = next(s, h("10:00"))
        #expect(n?.kind == .problem && n?.action == .openSettings)
        #expect(next(s, h("18:00"), shown: [n!.id]) == nil)
        // La lectura de en medio cambia la última buena: sigue siendo la misma caducidad.
        var later = s
        later.statuses[.calendar]?.lastSuccess = h("10:05")
        #expect(next(later, h("10:30"), shown: [n!.id]) == nil)
        #expect(n?.actionTitle == "Abrir Ajustes")
    }

    @Test func silencioQueCruzaLaMedianoche() {
        let st = AppSettings()
        for (time, silent) in [("22:29", false), ("22:30", true), ("23:59", true), ("00:00", true), ("07:29", true), ("07:30", false)] {
            #expect(decider.isSilenced(settings: st, now: h(time), calendar: madrid) == silent, "\(time)")
        }
        // Manda la hora del reloj, también las noches del cambio de hora.
        #expect(decider.isSilenced(settings: st, now: at("2026-03-29 07:29"), calendar: madrid))
        #expect(!decider.isSilenced(settings: st, now: at("2026-10-25 07:30"), calendar: madrid))
        var day = AppSettings(); day.quietFrom = 13 * 60; day.quietTo = 15 * 60
        #expect(decider.isSilenced(settings: day, now: h("14:00"), calendar: madrid))
        #expect(!decider.isSilenced(settings: day, now: h("15:00"), calendar: madrid))
        var none = AppSettings(); none.quietFrom = 600; none.quietTo = 600
        #expect(!decider.isSilenced(settings: none, now: h("10:00"), calendar: madrid))
        let s = snap(events: [ev("x", h("23:00"), h("23:30"))])
        #expect(next(s, h("22:55")) == nil)
    }

    @Test func silenciadoOApagado() {
        var muted = AppSettings(); muted.mutedUntil = h("16:00")
        #expect(next(fisica, h("15:25"), settings: muted) == nil)
        #expect(decider.isSilenced(settings: muted, now: h("15:59"), calendar: madrid))
        #expect(!decider.isSilenced(settings: muted, now: h("16:00"), calendar: madrid))
        var off = AppSettings(); off.notchNotices = false
        #expect(next(fisica, h("15:25"), settings: off) == nil)
    }

    @Test func saludos() {
        var st = AppSettings(); st.userName = " Alex "
        func greet(_ g: Greeting, _ s: Snapshot, _ settings: AppSettings = AppSettings()) -> Notice {
            decider.greeting(g, plan: plan(s, h("09:00")), settings: settings, now: h("09:00"), calendar: madrid)
        }
        #expect(greet(.newDay(hour: 9), snap(), st).title == "Buenos días, Alex")
        #expect(greet(.newDay(hour: 14), snap()).title == "Buenas tardes")
        #expect(greet(.newDay(hour: 21), snap()).title == "Buenas noches")
        #expect(greet(.newDay(hour: 4), snap()).title == "Buenas noches")
        #expect(greet(.longTime, snap()).title == "Cuánto tiempo")
        #expect(greet(.sameDay, snap()).title == "Hola de nuevo")
        #expect(greet(.sameDay, snap(mails: [mail("a", h("08:00"))])).detail == "Solo un correo te necesita, el de García.")
        let long = String(repeating: "Remitente ", count: 30)
        #expect(greet(.sameDay, snap(mails: [letter("a", "s", h("08:00"), from: long)])).detail
                == "Solo un correo te necesita, el de Remitente Remitente Remitente…")
        #expect(greet(.sameDay, snap(work: [work("x", h("23:00")), work("y", h("23:00"))])).detail == "2 cosas te necesitan.")
        #expect(greet(.sameDay, snap(events: [ev("e", h("10:00"), h("11:00"))])).detail == "Nada te necesita. Lo siguiente, a las 10:00.")
        #expect(greet(.sameDay, snap(down: [.gmail: .offline])).detail == "No he podido leer Gmail.")
        #expect(greet(.sameDay, Snapshot(generatedAt: h("08:00"))).detail == "Conecta Google para ver tu día.")
    }
}
