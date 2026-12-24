import Foundation
import Testing
@testable import NimbusCore

/// Cuántas entradas salen para cada widget con un día normal. Con el tope de 180 eran 180 en «Lo siguiente», «Hueco libre» y «Hoy».
@Suite struct WidgetEntriesCountTests {
    @Test func cuantasEntradas() {
        let tomorrow = ev("m", at("2026-12-24 10:00"), at("2026-12-24 11:00"), title: "Tutoría")
        var full = snap(events: [ev("a", h("09:00"), h("10:30"), title: "Álgebra"), ev("f", h("15:30"), h("17:00"), title: "Física"),
                                 ev("e", h("18:00"), h("19:30"), title: "Entreno"), tomorrow], mails: [letter("c", "Jueves", h("07:30"))])
        full.assignments = [work("Informe", h("23:59"))]
        var settings = AppSettings()
        settings.courses = [Course(name: "Álgebra lineal", totalLessons: 32, doneLessons: 14)]
        for (name, s, now) in [("normal 8:00", full, "08:00"), ("normal 14:00", full, "14:00"), ("solo mañana 10:00, visto 14:00", snap(events: [tomorrow]), "14:00")] {
            let d = deck(s, h(now), settings: settings)
            let counts = WidgetKind.allCases.map { "\($0) \(WidgetTicks.schedule(for: $0, deck: d, now: h(now), calendar: madrid).dates.count)" }
            #expect(WidgetKind.allCases.allSatisfy { WidgetTicks.schedule(for: $0, deck: d, now: h(now), calendar: madrid).dates.count <= 60 }, "\(name)")
            print("ENTRADAS [\(name)] " + counts.joined(separator: ", "))
        }
    }
}
