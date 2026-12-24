import Foundation
import Testing
@testable import NimbusCore

@Suite struct BoardReplyTests {
    @Test func laDelPrototipo() throws {
        let i = sample()
        let d = try #require(maker.reply(to: "sample-mail", i))
        #expect(d.to == "García" && d.subject == "Tutoría" && d.said?.contains("16:00") == true)
        #expect(d.options.map(\.stone.top) == ["17:30", "16:00"] && d.options.map(\.stone.bottom) == ["proponer", "aceptar"])
        #expect(d.options[0].text == "Hola, García: mañana a las 16:00 tengo grupo de estudio y acabo a las 17:30. ¿Te viene bien a esa hora?")
        #expect(d.options[1].text == "Hola, García: me viene bien mañana a las 16:00. Allí estaré.")
        #expect(d.options[0].at == at("2026-12-24 17:30") && d.opening == d.options[0].text)
    }

    private func draft(_ events: [DayEvent], down: [Source: SourceStatus.State] = [:], work: WorkBook = WorkBook(), from: String = "García") -> ReplyDraft? {
        let s = snap(events: events, mails: [letter("m", "¿Te viene bien el jueves a las 16:00?", h("09:00"), from: from)], down: down)
        return maker.reply(to: "m", input(s, h("13:00"), work: work))
    }
    private func thu(_ from: String, _ to: String, _ title: String = "Física") -> DayEvent {
        ev(from, at("2026-12-24 \(from)"), at("2026-12-24 \(to)"), title: title)
    }

    @Test func sinChoqueAceptarEsLaPrimera() {
        let d = draft([thu("18:00", "19:00")])
        #expect(d?.options.map(\.stone.bottom) == ["aceptar"])
        #expect(d?.opening == "Hola, García: me viene bien mañana a las 16:00. Allí estaré.")
    }

    @Test func siElRatoDeDespuesNoEstaLibreNoSePropone() {
        #expect(draft([thu("16:00", "17:00"), thu("17:30", "18:30", "Inglés")])?.options.map(\.stone.bottom) == ["aceptar"])
        #expect(draft([thu("16:00", "22:00")])?.options.map(\.stone.bottom) == ["aceptar"], "tampoco a deshoras")
        #expect(draft([thu("16:00", "17:00"), thu("18:00", "19:00", "Inglés")])?.options.first?.stone.top == "17:00")
    }

    @Test func choqueQueEmpiezaDespues() {
        #expect(draft([thu("16:30", "17:30")])?.options.first?.text == "Hola, García: mañana tengo Física de 16:30 a 17:30. ¿Te viene bien a las 17:30?")
        #expect(draft([thu("15:00", "16:30", "Dentista"), thu("16:30", "17:00")])?.options.first?.text.contains("tengo otra cosa y acabo a las 17:00") == true)
    }

    @Test func sinCalendarNoSeSugiereNada() {
        let d = draft([], down: [.calendar: .offline])
        #expect(d?.options.isEmpty == true && d?.opening == "Hola, García:")
    }

    @Test func loGuardadoMandaYSinNombreSeSaludaASecas() {
        var w = WorkBook(); w.drafts = ["m": "Lo mío."]
        #expect(draft([], work: w)?.opening == "Lo mío.")
        w.drafts = ["m": "  "]
        #expect(draft([], work: w)?.opening.hasPrefix("Hola, García") == true)
        let s = snap(mails: [letter("m", "", h("09:00"), from: "x@example.com")])
        let d = maker.reply(to: "m", input(s, h("13:00")))
        #expect(d?.opening == "Hola:" && d?.subject == "Sin asunto" && d?.options.isEmpty == true && d?.said == nil)
        #expect(maker.reply(to: "otro", input(s, h("13:00"))) == nil)
    }
}
