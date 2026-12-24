import Foundation
import NimbusCore
import Testing
@testable import NimbusAI

private func json(_ o: [String: Any], status: Int = 200) -> FakeServer.Reply {
    .init(status: status, headers: ["Content-Type": "application/json"], chunks: [Data(obj(o).utf8)])
}
private func base(_ code: Int) -> [String: Any] { ["base_resp": ["status_code": code, "status_msg": "x"]] }
private let codes: [(Int, AIError)] = [(1004, .invalidKey), (2049, .invalidKey), (1008, .noCredit), (2056, .planQuota),
                                       (2067, .planQuota), (1002, .tooManyRequests(retryAfter: nil)),
                                       (2062, .tooManyRequests(retryAfter: nil)), (9999, .rejected(status: 9999))]

@Suite struct ServerTests {
    @Test func deFabricaElInternacionalYSeGuardaElElegido() throws {
        #expect(AIConfig().minimaxServer == .international)
        var config = AIConfig()
        config.minimaxServer = .china
        #expect(try JSONDecoder().decode(AIConfig.self, from: JSONEncoder().encode(config)) == config)
        let old = try JSONDecoder().decode(AIConfig.self, from: Data(#"{"provider":"minimax"}"#.utf8))
        #expect(old.provider == .minimax && old.minimaxServer == .international)
        #expect(config.spec(for: .claude).base.absoluteString == "https://api.anthropic.com")
    }

    @Test func cadaWebConSusDirecciones() {
        for (server, domain, terms) in [(MiniMaxServer.international, "minimax.io", "terms-of-service"), (.china, "minimax.cn", "user-agreement")] {
            let spec = AIProvider.minimax.spec(server: server)
            #expect(spec.base.absoluteString == "https://api.\(domain)/anthropic")
            #expect(spec.keyPage.absoluteString == "https://platform.\(domain)")
            #expect(spec.privacyPage.absoluteString == "https://platform.\(domain)/protocol/privacy-policy")
            #expect(spec.termsPage?.absoluteString == "https://platform.\(domain)/protocol/\(terms)")
            #expect(AIClient(provider: .minimax, keys: MemoryAIKeys(), server: server).base == spec.base)
        }
    }

    @Test func laPreguntaVaSoloAlElegidoYCambiarAbreOtroHilo() async throws {
        let bench = Bench()
        bench.configure { $0.provider = .minimax; $0.minimaxServer = .china }
        _ = try await bench.ask("uno")
        #expect(bench.server.requests.isEmpty && bench.china.requests.count == 1)
        bench.configure { $0.minimaxServer = .international }
        _ = try await bench.ask("dos")
        #expect(bench.server.requests.count == 1 && bench.china.requests.count == 1)
        #expect(bench.server.requests[0].json["messages"]?.array?.count == 1)
    }

    @Test func enClaudeLaWebDeMiniMaxNoCuenta() async throws {
        let bench = Bench()
        _ = try await bench.ask("uno")
        bench.configure { $0.minimaxServer = .china }
        _ = try await bench.ask("dos")
        #expect(bench.china.requests.isEmpty)
        #expect(bench.server.requests[1].json["messages"]?.array?.count == 3)
    }

    @Test(arguments: MiniMaxServer.allCases) func unaClaveRechazadaDiceEnQueWebYNoSeProbaEnLaOtra(_ web: MiniMaxServer) async throws {
        let bench = Bench(fail(401, "authentication_error"))
        bench.china.set(fail(401, "authentication_error"))
        bench.configure { $0.provider = .minimax; $0.minimaxServer = web }
        await #expect(throws: AIError.keyNotRecognized(web)) { try await bench.ask() }
        #expect(bench.server.requests.count + bench.china.requests.count == 1)
    }

    @Test func elTextoDeCadaWeb() {
        #expect(AIError.keyNotRecognized(.international).errorDescription
                == "MiniMax no reconoce esta clave en minimax.io. Si la creaste en la web china, elige minimax.cn.")
        #expect(AIError.keyNotRecognized(.china).errorDescription
                == "MiniMax no reconoce esta clave en minimax.cn. Si la creaste en la web internacional, elige minimax.io.")
    }
}

@Suite struct ModelTests {
    @Test func losTresDeMiniMaxEnOrdenYM4SeConserva() {
        #expect(AIProvider.minimax.spec.models.map(\.id) == ["DeepSeek-Flash", "MiniMax-M3.1-Flash", "MiniMax-M4"])
        #expect(AIProvider.claude.spec.models.map(\.id) == ["claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"])
        #expect(AIProvider.allCases.flatMap(\.spec.models).allSatisfy { !$0.hint.isEmpty })
        var config = AIConfig()
        #expect(config.model(for: .minimax).id == "DeepSeek-Flash")
        config.setModel("MiniMax-M4", for: .minimax)
        #expect(config.model(for: .minimax).id == "MiniMax-M4")
    }

    @Test func elEsfuerzoLoDiceElModelo() {
        for model in AIProvider.allCases.flatMap(\.spec.models) {
            let medium = ["MiniMax-M3.1-Flash", "DeepSeek-Flash"].contains(model.id)
            #expect(model.effort(for: .everyday) == (medium ? "medium" : "low"), "\(model.id)")
            #expect(model.effort(for: .planWeek) == "medium")
        }
    }

    @Test func clavesDePlan() throws {
        #expect(try APIKey("sk-cp-inventada").isPlanKey)
        #expect(try !APIKey("sk-api-inventada").isPlanKey)
    }
}

@Suite struct MiniMaxErrorTests {
    @Test(arguments: codes) func conEstado200(_ code: Int, _ expected: AIError) async throws {
        let bench = Bench(json(base(code)))
        bench.configure { $0.provider = .minimax }
        await #expect(throws: expected.naming(.minimax, .international)) { try await bench.ask() }
        #expect(bench.store.spentUSD(now: now, calendar: madrid) == 0)
    }

    @Test(arguments: codes) func alComprobarLaClave(_ code: Int, _ expected: AIError) async throws {
        let server = FakeServer(json(base(code)))
        let client = AIClient(provider: .minimax, keys: MemoryAIKeys(), base: server.url) { _ in }
        await #expect(throws: expected.naming(.minimax, .international)) { try await client.check(APIKey(secretKey)) }
    }

    /// La lista de modelos sale aunque no quede saldo: solo una pregunta lo dice.
    @Test(arguments: [("sk-api-inventada", 1008, AIError.noBalance), ("sk-cp-inventada", 2053, .planQuota), ("sk-cp-inventada", 2056, .planQuota), ("sk-cp-inventada", 2061, .modelNotInPlan)])
    func comprobarHaceUnaPreguntaDeVerdad(_ key: String, _ code: Int, _ expected: AIError) async throws {
        let models = json(["data": []])
        let server = FakeServer(models, fail(400, "invalid_request_error", message: "insufficient balance (\(code))"), models, ok([.text("Hola.")], stop: "max_tokens"))
        let client = AIClient(provider: .minimax, keys: MemoryAIKeys(), server: .china, base: server.url) { _ in }
        await #expect(throws: expected) { try await client.check(APIKey(key), model: "MiniMax-M3.1-Flash") }
        try await client.check(APIKey(key), model: "MiniMax-M3.1-Flash")
        #expect(server.requests.map(\.path) == ["/v1/models", "/v1/messages", "/v1/models", "/v1/messages"])
        let asked = server.requests[1]
        #expect(asked.json["model"]?.string == "MiniMax-M3.1-Flash" && asked.json["max_tokens"]?.int == 16 && asked.headers["x-api-key"] == key)
        #expect(asked.json["messages"] == .array([.object(["role": .string("user"), "content": .string("Hola")])]))
    }

    @Test func unExitoDeMiniMaxNoEsUnError() async throws {
        let server = FakeServer(json(base(0)))
        try await AIClient(provider: .minimax, keys: MemoryAIKeys(), base: server.url) { _ in }.check(APIKey(secretKey))
    }

    @Test func laCuotaAgotadaNoSeReintenta() async throws {
        let bench = Bench(fail(429, "rate_limit_error", message: "usage limit exceeded (2056)"))
        bench.configure { $0.provider = .minimax }
        await #expect(throws: AIError.planQuota) { try await bench.ask() }
        #expect(bench.server.requests.count == 1 && bench.waits.list.isEmpty)
    }

    @Test func dentroDelFlujo() async throws {
        for body in ["data: \(obj(base(1008)))\n\n",
                     event(["type": "error", "error": ["type": "api_error", "message": "insufficient balance (1008)"]])] {
            let bench = Bench(ok(body))
            bench.configure { $0.provider = .minimax }
            await #expect(throws: AIError.noBalance) { try await bench.ask() }
        }
    }
}

@Suite struct SilentReplyTests {
    @Test func unaPropuestaSinTextoTraeSuFrase() async throws {
        let bench = Bench(ok([.tool("proponer_invitacion", ["evento": "E2", "respuesta": "aceptar"])], stop: "tool_use"))
        let live = Live()
        let answer = try await bench.assistant.ask("¿La acepto?", snapshot: snapshot(), courses: courses, now: now, calendar: madrid) { live.add($0) }
        #expect(answer.text == "Te propongo aceptar la invitación." && live.text == answer.text)
        #expect(answer.proposals.count == 1)
    }

    @Test func siTodoSeDescartaTampocoLlegaVacio() async throws {
        let bench = Bench(ok([.tool("proponer_hecho", ["cosa": "T9"])], stop: "tool_use"))
        let answer = try await bench.ask()
        #expect(answer.proposals.isEmpty && !answer.text.isEmpty)
    }

    @Test func cadaPropuestaSuFrase() {
        let block = Proposal.calendarBlock(title: "x", start: now, end: now, forID: "y")
        #expect(Assistant.phrase(for: [block]) == "Te propongo este rato.")
        #expect(Assistant.phrase(for: [block, block]) == "Te propongo estos ratos.")
        #expect(Assistant.phrase(for: [.draftReply(mailID: "m", text: "t")]) == "Te propongo esta respuesta.")
        #expect(Assistant.phrase(for: [.markDone(.task, id: "t"), block]) == "Te propongo esto.")
    }
}

@Suite struct IdentityTests {
    @Test func nadaDiceElNombreDeLaApp() async throws {
        let bench = Bench()
        _ = try await bench.ask()
        let client = AIClient(provider: .claude, keys: MemoryAIKeys(), base: bench.server.url) { _ in }
        try await client.check(APIKey(secretKey))
        #expect(bench.server.requests.count == 2)
        #expect(bench.server.requests.allSatisfy { $0.headers["user-agent"] == "assistant-client/1.0" })
    }
}
