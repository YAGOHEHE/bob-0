import Foundation
import Testing
@testable import NimbusCore

/// Fallos que encontró la revisión.
@Suite struct ReviewCoreTests {
    private func partial(_ source: Source, _ why: String, work: [Assignment] = []) -> Snapshot {
        var s = snap(work: work)
        s.statuses[source] = SourceStatus(state: .partial(why), lastSuccess: h("11:00"))
        return s
    }

    @Test func leidoEnParteNoEsNoHaberLeido() {
        let why = "No he podido leer uno de tus calendarios."
        let course = Course(name: "Lógica", totalLessons: 3)
        let p = plan(partial(.calendar, why), h("12:00"), courses: [course])
        #expect(p.detail == why && p.headline == "Nada te necesita")
        #expect(!p.gaps.isEmpty && p.suggestion != nil && p.pose == .calm)
        // Con una clase sin leer no se sabe qué vence.
        let q = plan(partial(.classroom, "No he podido leer una de tus clases."), h("12:00"), courses: [course])
        #expect(q.headline == "Me falta algo por leer" && q.suggestion == nil)
    }

    @Test func frasesDelCalendarioQueSeanVerdad() {
        let pending = [mail("a", h("09:00"))]
        let free = plan(snap(events: [ev("Biblioteca", h("18:00"), h("19:00"), busy: false)], mails: pending), h("12:00"))
        #expect(free.detail == "Luego, Biblioteca a las 18:00.")
        let allDay = ev("Exámenes", at("2026-12-23 00:00"), at("2026-12-24 00:00"), allDay: true)
        #expect(plan(snap(events: [allDay]), h("12:00")).detail == "Hoy, Exámenes, todo el día.")
        #expect(plan(snap(events: [allDay], mails: pending), h("12:00")).detail == "Hoy, Exámenes, todo el día.")
        var none = snap()
        none.statuses[.calendar] = SourceStatus(state: .failed(SourceStatus.noCalendars))
        let p = plan(none, h("12:00"))
        #expect(p.detail == SourceStatus.noCalendars && p.headline == "Me falta algo por leer" && p.gaps.isEmpty)
    }

    @Test func saludoConFallosNoSonrie() {
        let decider = NoticeDecider()
        func face(_ s: Snapshot) -> Notice.Face {
            decider.greeting(.sameDay, plan: plan(s, h("09:00")), settings: AppSettings(), now: h("09:00"), calendar: madrid).face
        }
        #expect(face(snap()) == .happy)
        #expect(face(snap(down: [.gmail: .offline])) == .look)
        #expect(face(partial(.calendar, "No he podido leer uno de tus calendarios.")) == .look)
    }

    @Test func entregaEnPluralConcuerda() {
        let s = snap(work: [work("Problemas del tema 7", h("23:59"))])
        let n = NoticeDecider().next(plan: plan(s, h("09:00")), snapshot: s, settings: AppSettings(), shown: [], lastShown: nil, now: h("09:00"), calendar: madrid)
        #expect(n?.title == "Entrega a las 23:59" && n?.detail == "Problemas del tema 7, de Cálculo.")
    }

    @Test func remitentesAutomaticos() {
        for address in ["auto-confirm@example.com", "alerts@example.com", "automated@example.com", "notify@example.com"] {
            #expect(MailRule.isAutomatic(address), "\(address)")
        }
        #expect(!MailRule.isAutomatic("alberto.garcia@example.com"))
    }

    @MainActor @Test func relojAtrasadoYPocasEscrituras() {
        var saves: [Date] = [], greetings = 0, now = h("10:00")
        // La marca guardada quedó en el futuro: el reloj se corrigió.
        let r = ReturnDetector(lastSeen: at("2026-12-25 10:00"), minimumAway: 4 * 3600, calendar: madrid, idleSeconds: { 0 }, isLocked: { false },
                               save: { saves.append($0) }, greet: { _ in greetings += 1 })
        r.check(now: now)
        #expect(r.lastSeen == now && saves == [now] && greetings == 0)
        saves = []
        for _ in 0..<1200 {
            now += 3
            r.check(now: now)
        }
        #expect(saves.count <= 61, "como mucho una vez por minuto")
        r.flush()
        #expect(saves.last == now)
    }
}
