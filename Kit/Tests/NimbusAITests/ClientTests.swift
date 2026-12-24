import Foundation
import NimbusCore
import Testing
@testable import NimbusAI

@Suite struct RequestTests {
    @Test func claude() async throws {
        let bench = Bench()
        let answer = try await bench.ask()
        let request = try #require(bench.server.requests.first)
        #expect(request.method == "POST" && request.path == "/v1/messages")
        #expect(request.headers["x-api-key"] == secretKey)
        #expect(request.headers["anthropic-version"] == "2023-06-01")
        #expect(request.headers["anthropic-beta"] == "server-side-fallback-2026-07-01")
        let body = request.json
        #expect(body["model"]?.string == "claude-sonnet-5-6")
        #expect(body["fallbacks"]?.string == "default")
        #expect(body["output_config"]?["effort"]?.string == "low")
        #expect(body["tool_choice"]?.type == "auto")
        #expect(body["max_tokens"]?.int == 8000)
        #expect(body["stream"] == .bool(true))
        #expect(body["thinking"] == nil && body["temperature"] == nil)
        #expect(request.headers["cookie"] == nil)
        #expect(answer.text == "Vale.")
        // 1000 de entrada a 2 USD y 100 de salida a 10 USD por millón.
        #expect(abs(answer.costUSD - 0.003) < 1e-9)
        #expect(abs(bench.store.spentUSD(now: now, calendar: madrid) - 0.003) < 1e-9)
    }

    @Test func minimaxSiempreLlevaEsfuerzoYNuncaRelevo() async throws {
        let bench = Bench()
        bench.configure { $0.provider = .minimax }
        _ = try await bench.ask(kind: .planWeek)
        let request = try #require(bench.server.requests.first)
        #expect(request.json["model"]?.string == "DeepSeek-Flash")
        #expect(request.json["output_config"]?["effort"]?.string == "medium")
        #expect(request.json["fallbacks"] == nil && request.headers["anthropic-beta"] == nil)
        // Los correos empiezan apagados.
        #expect(!request.text.contains("García"))
        #expect(request.text.contains("No tienes permiso para ver: correos"))
    }

    @Test func haikuNoPideRelevo() async throws {
        let bench = Bench()
        bench.configure { $0.setModel("claude-haiku-5-5", for: .claude) }
        _ = try await bench.ask()
        #expect(bench.server.requests[0].json["fallbacks"] == nil)
        #expect(bench.server.requests[0].headers["anthropic-beta"] == nil)
    }

    @Test(arguments: AIProvider.allCases) func comprobarLaClave(_ provider: AIProvider) async throws {
        let server = FakeServer(.init(chunks: [Data(#"{"data":[]}"#.utf8)]))
        let client = AIClient(provider: provider, keys: MemoryAIKeys(), base: server.url) { _ in }
        try await client.check(APIKey(secretKey))
        #expect(server.requests[0].method == "GET" && server.requests[0].path == "/v1/models")
        server.set(fail(401, "authentication_error"))
        await #expect(throws: AIError.invalidKey.naming(provider, .international)) { try await client.check(APIKey(secretKey)) }
        await #expect(throws: AIError.noKey) { try await client.check() }
    }

    @Test func soloHTTPSALosDosServidores() {
        #expect(AIProvider.claude.spec.base.absoluteString == "https://api.anthropic.com")
        #expect(AIProvider.minimax.spec.base.absoluteString == "https://api.minimax.io/anthropic")
    }
}

@Suite struct StreamTests {
    @Test func trozosPartidosPorCualquierByte() async throws {
        let text = "¿Mañana? Sí: 中文 y 👀."
        let data = Data(stream([.text(text)]).utf8)
        // De tres en tres: parte líneas y también caracteres de 2, 3 y 4 bytes.
        let pieces = stride(from: 0, to: data.count, by: 3).map { data.subdata(in: $0..<min($0 + 3, data.count)) }
        let bench = Bench(.init(chunks: pieces))
        let live = Live()
        let answer = try await bench.assistant.ask("hola", snapshot: snapshot(), courses: [], now: now, calendar: madrid) { live.add($0) }
        #expect(answer.text == text)
        #expect(live.text == text)
    }

    @Test func errorDentroDelFlujo() async throws {
        let body = stream([.text("A medi")], finish: false) + event(["type": "error", "error": ["type": "overloaded_error", "message": "Overloaded"]])
        let bench = Bench(ok(body))
        await #expect(throws: AIError.serviceDown) { try await bench.ask() }
        #expect(bench.server.requests.count == 1)
    }

    @Test(arguments: [false, true]) func corteAMedias(_ abrupt: Bool) async throws {
        let bench = Bench(.init(chunks: [Data(stream([.text("Tienes una clase a las")], finish: false).utf8)], abort: abrupt))
        await #expect(throws: AIError.cutOff) { try await bench.ask() }
        #expect(bench.server.requests.count == 1)
        // Se apunta lo que ya se sabe que se ha gastado.
        #expect(bench.store.spentUSD(now: now, calendar: madrid) >= 0.002)
    }

    @Test func negativaYRespuestaCortadaNoEntranEnLaConversacion() async throws {
        let bench = Bench(ok([.text("No pue")], stop: "refusal"), ok([.text("Larga")], stop: "max_tokens"), ok(stream()))
        await #expect(throws: AIError.refused) { try await bench.ask("primera") }
        await #expect(throws: AIError.truncated) { try await bench.ask("segunda") }
        _ = try await bench.ask("tercera")
        #expect(bench.server.requests[2].json["messages"]?.array?.count == 1)
    }
}

final class Live: @unchecked Sendable {
    private let lock = NSLock()
    private var all = ""
    var text: String { lock.withLock { all } }
    func add(_ s: String) { lock.withLock { all += s } }
}

@Suite struct FailureTests {
    @Test func redireccionNoSeLlevaLaClave() async throws {
        let other = FakeServer(ok(stream()))
        let bench = Bench(.init(status: 307, headers: ["Location": "\(other.url)/v1/messages"]))
        await #expect(throws: AIError.badResponse) { try await bench.ask() }
        #expect(bench.server.requests.count == 1)
        #expect(other.requests.isEmpty)
    }

    @Test func claveMalaYSinSaldoNoSeReintentan() async throws {
        for (reply, error) in [(fail(401, "authentication_error"), AIError.invalidKey), (fail(402, "billing_error"), .noCredit),
                               (fail(429, "rate_limit_error", details: ["error_code": "enforced_spend_limit_reached"]), .noCredit),
                               (fail(400, "invalid_request_error"), .rejected(status: 400))] {
            let bench = Bench(reply)
            await #expect(throws: error) { try await bench.ask() }
            #expect(bench.server.requests.count == 1)
            #expect(bench.store.spentUSD(now: now, calendar: madrid) == 0)
        }
    }

    @Test func demasiadasPeticionesEsperaLoQueDiceYSeRindeALaTercera() async throws {
        let bench = Bench(fail(429, "rate_limit_error", headers: ["retry-after": "3"]))
        await #expect(throws: AIError.tooManyRequests(retryAfter: 3)) { try await bench.ask() }
        #expect(bench.server.requests.count == 3)
        #expect(bench.waits.list == [3, 3])
    }

    @Test func unaEsperaLargaNoSeReintenta() async throws {
        let bench = Bench(fail(429, "rate_limit_error", headers: ["retry-after": "600"]))
        await #expect(throws: AIError.tooManyRequests(retryAfter: 600)) { try await bench.ask() }
        #expect(bench.server.requests.count == 1)
    }

    @Test func saturadoYLuegoBien() async throws {
        let bench = Bench(fail(529, "overloaded_error"), ok(stream()))
        #expect(try await bench.ask().text == "Vale.")
        #expect(bench.waits.list == [1])
    }

    @Test func sinConexion() async throws {
        // Un puerto en el que no escucha nadie.
        let bench = Bench(base: URL(string: "http://127.0.0.1:1")!)
        await #expect(throws: AIError.offline) { try await bench.ask() }
        #expect(bench.waits.list == [1, 2])
    }

    @Test func niLaClaveNiElContenidoEnLosErrores() async throws {
        let echo = "\(secretKey) García Repaso del jueves"
        let replies = [fail(401, "authentication_error", message: echo), fail(400, "invalid_request_error", message: echo), fail(500, message: echo),
                       ok("data: \(echo)\n\n"), ok(event(["type": "error", "error": ["type": echo, "message": echo]]))]
        for reply in replies {
            let bench = Bench(reply)
            do {
                _ = try await bench.ask("¿Qué dice García?")
                Issue.record("tenía que fallar")
            } catch {
                for text in [String(describing: error), String(reflecting: error), error.localizedDescription] {
                    #expect(!text.contains("SECRETA") && !text.contains("García") && !text.contains("Repaso"))
                }
            }
        }
        let key = try APIKey(secretKey)
        var dumped = ""
        dump(key, to: &dumped)
        for text in [dumped, "\(key)", String(reflecting: key), String(describing: [key])] { #expect(!text.contains("SECRETA")) }
        #expect(key.masked == "••••wxyz")
        #expect(throws: AIError.badKeyFormat) { try APIKey("sk-con\r\nx-otra: 1") }
    }
}

@Suite struct CancelTests {
    private func hanging() -> FakeServer.Reply { .init(chunks: [Data(stream([.text("Pensando")], finish: false).utf8)], hang: true) }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    @Test func cancelarCortaLaPeticion() async throws {
        let bench = Bench(hanging())
        let live = Live()
        let task = Task { try await bench.assistant.ask("hola", snapshot: snapshot(), courses: [], now: now, calendar: madrid) { live.add($0) } }
        try await until { !live.text.isEmpty }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        try await until { bench.server.closedByClient == 1 }
        #expect(bench.store.spentUSD(now: now, calendar: madrid) > 0)
    }

    @Test func unaPreguntaNuevaCancelaLaAnterior() async throws {
        let bench = Bench(hanging(), ok(stream([.text("Segunda.")])))
        let first = Task { try await bench.ask("primera") }
        try await until { bench.server.requests.count == 1 }
        let second = try await bench.ask("segunda")
        #expect(second.text == "Segunda.")
        await #expect(throws: CancellationError.self) { try await first.value }
        try await until { bench.server.closedByClient >= 1 }
        #expect(bench.server.requests[1].json["messages"]?.array?.count == 1)
    }
}
