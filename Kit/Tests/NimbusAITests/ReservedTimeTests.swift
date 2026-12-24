import Foundation
import NimbusCore
import Testing
@testable import NimbusAI

/// Los ratos reservados en la app: cuentan como calendario, y su título solo sale con el permiso de donde viene.
@Suite struct ReservedTimeTests {
    private func reserved() -> Snapshot {
        var s = snapshot()
        s.assignments = []
        s.events = [ReservedTime.event(id: "r", title: "Redacción secreta", start: at("2027-01-13 10:00"), end: at("2027-01-13 11:00"), titleFrom: .tasks)]
        return s
    }

    private func sentText(_ request: FakeServer.Request) -> String { userTexts(request).joined(separator: "\n") }

    @Test(arguments: [(true, true), (true, false), (false, true), (false, false)])
    func lasCuatroCombinaciones(calendar: Bool, tasks: Bool) async throws {
        let bench = Bench()
        bench.configure { $0.allow(.calendar, calendar, for: .claude); $0.allow(.tasks, tasks, for: .claude) }
        let answer = try await bench.ask(reserved())
        let request = try #require(bench.server.requests.last)
        #expect(request.text.contains("Redacción secreta") == (calendar && tasks))
        #expect(request.text.contains("\"título\\\":\\\"Reservado\\\"") == (calendar && !tasks))
        #expect(answer.sent.items.contains { $0.kind == .event } == calendar)
        // Lo que se enseña como enviado es, línea por línea, lo que ha salido.
        let out = sentText(request)
        for line in answer.sent.serialized.split(separator: "\n") { #expect(out.contains(line), "\(line)") }
        for line in out.split(separator: "\n") where line.hasPrefix("{") { #expect(answer.sent.serialized.contains(line), "\(line)") }
    }

    @Test func alApagarTareasNiElResumenArrastraElTitulo() async throws {
        let bench = Bench()
        bench.server.set(ok([.text("Tienes Redacción secreta mañana.")]))
        _ = try await bench.ask(reserved())
        bench.configure { $0.allow(.tasks, false, for: .claude) }
        let answer = try await bench.ask(reserved())
        let request = try #require(bench.server.requests.last)
        #expect(!request.text.contains("Redacción secreta"))
        #expect(!answer.sent.serialized.contains("Redacción secreta"))
    }
}
