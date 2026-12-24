import Foundation
import NimbusAI
import Testing

/// Una comprobación que se queda esperando hasta que la prueba la suelta.
private actor Gate {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var calls = 0
    func wait() async { calls += 1; await withCheckedContinuation { waiting.append($0) } }
    func open() { waiting.forEach { $0.resume() }; waiting = [] }
    func arrived(_ n: Int) async { while calls < n { await Task.yield() } }
}

private actor Asked {
    private(set) var servers: [MiniMaxServer] = []
    func add(_ server: MiniMaxServer) { servers.append(server) }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct AISettingsModelTests {
    private let keys = MemoryAIKeys()
    private let gate = Gate()

    /// Las claves acabadas en 1111 tardan; las demás, no.
    private func model(slowCheck: Bool = false) -> AISettingsModel {
        let gate = gate
        return AISettingsModel(store: AIStore(directory: nil), keys: keys) { _, key in
            if key?.masked.hasSuffix("1111") ?? slowCheck { await gate.wait() }
        }
    }

    @Test func conUnaComprobacionEnMarchaNoSeGuardaOtra() async throws {
        let model = model()
        model.draft = "clave-vieja-1111"
        let first = Task { await model.save() }
        await gate.arrived(1)
        // Intro otra vez, con otra clave escrita.
        model.draft = "clave-nueva-2222"
        await model.save()
        #expect(model.status == .checking)
        await gate.open(); await first.value
        #expect(try keys.key(for: .claude)?.masked == "••••1111")
        // Lo que se estaba escribiendo no se borra.
        #expect(model.draft == "clave-nueva-2222")
    }

    @Test func borrarAnulaLoQueEstabaEnMarcha() async throws {
        try keys.save(APIKey("clave-inventada-7f3a"), for: .claude)
        let model = model(slowCheck: true)
        let check = Task { await model.check() }
        await gate.arrived(1)
        model.remove()
        await gate.open(); await check.value
        #expect(model.status == .idle && model.savedKey == nil)

        model.draft = "clave-nueva-1111"
        let save = Task { await model.save() }
        await gate.arrived(2)
        model.remove()
        await gate.open(); await save.value
        #expect(try keys.key(for: .claude) == nil)
        #expect(model.status == .idle && model.savedKey == nil)
    }

    @Test func unaRespuestaViejaNoPisaALaNueva() async throws {
        let model = model()
        model.draft = "clave-vieja-1111"
        let slow = Task { await model.save() }
        await gate.arrived(1)
        // Ir a otra IA y volver deja el campo libre para guardar de nuevo.
        model.config.provider = .minimax
        model.config.provider = .claude
        model.draft = "clave-buena-2222"
        await model.save()
        await gate.open(); await slow.value
        #expect(try keys.key(for: .claude)?.masked == "••••2222")
        #expect(model.savedKey == "••••2222" && model.status == .good("Guardada. Funciona."))
    }

    @Test func introConElCampoVacioNoHaceNada() async {
        let model = model()
        await model.save()
        #expect(model.status == .idle)
    }

    @Test func cambiarDeWebCompruebaAllíLaClaveGuardada() async throws {
        try keys.save(APIKey("clave-inventada-7f3a"), for: .minimax)
        let store = AIStore(directory: nil), asked = Asked()
        var config = store.config
        config.provider = .minimax
        store.config = config
        let model = AISettingsModel(store: store, keys: keys) { _, _ in
            let server = store.config.minimaxServer
            await asked.add(server)
            if server == .international { throw AIError.invalidKey }
        }
        await model.check()
        #expect(model.status == .bad("MiniMax no reconoce esta clave en minimax.io. Si la creaste en la web china, elige minimax.cn."))
        model.draft = "a-medio-escribir"
        model.config.minimaxServer = .china
        await model.recheck?.value
        #expect(model.status == .good("Funciona.") && model.draft == "a-medio-escribir")
        #expect(await asked.servers == [.international, .china])
        #expect(store.config.minimaxServer == .china)
    }

    @Test func loComprobadoEnLaOtraWebNoSeGuarda() async throws {
        let model = model()
        model.config.provider = .minimax
        model.draft = "clave-vieja-1111"
        let save = Task { await model.save() }
        await gate.arrived(1)
        model.config.minimaxServer = .china
        await gate.open(); await save.value
        #expect(try keys.key(for: .minimax) == nil)
        #expect(model.status == .idle && model.draft == "clave-vieja-1111")
        #expect(model.recheck == nil)
    }

    @Test func unaClaveRechazadaDiceLaWeb() async {
        let store = AIStore(directory: nil)
        let model = AISettingsModel(store: store, keys: keys) { _, _ in throw AIError.invalidKey }
        model.config.provider = .minimax
        model.config.minimaxServer = .china
        model.draft = "clave-inventada-0000"
        await model.save()
        #expect(model.status == .bad("MiniMax no reconoce esta clave en minimax.cn. Si la creaste en la web internacional, elige minimax.io. No se ha guardado."))
        #expect((try? keys.key(for: .minimax)) == nil)
    }

    @Test func seSabeSiLaClaveEsDePlan() async {
        let model = model()
        model.config.provider = .minimax
        model.draft = "sk-cp-inventada-2222"
        await model.save()
        #expect(model.usesPlan && model.savedKey == "••••2222")
        model.config.provider = .claude
        #expect(!model.usesPlan)
        model.config.provider = .minimax
        #expect(model.usesPlan)
        model.remove()
        #expect(!model.usesPlan)
    }
}
