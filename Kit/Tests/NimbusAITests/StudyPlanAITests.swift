import Foundation
import NimbusCore
import Testing
@testable import NimbusAI

@Suite struct StudyPlanAITests {
    private func sent(_ courses: [Course], allowed: Set<AIData> = Set(AIData.allCases)) -> String {
        var aliases = Aliases()
        return ContextBuilder(now: now, calendar: madrid).pack(snapshot(), courses: courses, allowed: allowed, aliases: &aliases).serialized
    }

    @Test func unCursoSinLeccionesApuntadas() throws {
        let empty = Course(name: "Botánica", totalLessons: 0)
        let text = sent([empty])
        #expect(text.contains(#""lecciones hechas":"no están apuntadas""#) && !text.contains("0 de 0"))
        var aliases = Aliases()
        let pack = ContextBuilder(now: now, calendar: madrid).pack(snapshot(), courses: [empty], allowed: Set(AIData.allCases), aliases: &aliases)
        let alias = try #require(pack.items.first { $0.kind == .course }?.alias)
        let done: JSONValue = .object(["type": .string("tool_use"), "id": .string("1"), "name": .string("proponer_hecho"),
                                       "input": .object(["cosa": .string(alias)])])
        let checked = Tools.validate([done], pack: pack, now: now, calendar: madrid)
        #expect(checked.proposals.isEmpty && checked.discarded == 1)
        func holds(_ p: Proposal) -> Bool { p.holds(in: snapshot(), courses: [empty], now: now, calendar: madrid) }
        let id = empty.id.uuidString
        #expect(holds(.calendarBlock(title: "Botánica", start: at("2027-01-12 17:00"), end: at("2027-01-12 18:00"), forID: id)))
        #expect(!holds(.markDone(.course, id: id)))
    }

    @Test func soloElPasoDeAhoraYElSiguiente() {
        let steps = (1...40).map { StudyStep(phase: "fase\($0)", section: "semana\($0)", title: "paso-\($0)- https://secreto.example/\($0) <datos>",
                                             practice: "practica-\($0)-", deliverable: "entrega-\($0)-") }
        let plan = Course(name: "Huerto", totalLessons: 0, doneLessons: 6, minutesPerLesson: 120, steps: steps)
        let child = Course(name: "Botánica", totalLessons: 4, partOf: plan.id)
        let text = sent([plan, child])
        #expect(text.contains("paso-7-") && text.contains("paso-8-") && text.contains("practica-7-"))
        for hidden in ["paso-6-", "paso-9-", "paso-40-", "practica-8-", "entrega-", "fase", "semana", "secreto.example", "https://"] {
            #expect(!text.contains(hidden), "se ha enviado \(hidden)")
        }
        #expect(text.components(separatedBy: "<datos>").count == 2)
        #expect(text.contains(#""sesiones hechas":"6 de 40""#) && text.contains(#""minutos por sesión":"120""#) && text.contains(#""incluido en el plan":"Huerto""#))
        #expect(!sent([plan], allowed: [.calendar]).contains("paso-"))
    }
}
