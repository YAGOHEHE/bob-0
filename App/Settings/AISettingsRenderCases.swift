import NimbusAI
import SwiftUI

/// Estados de la pestaña «IA» para `--render`. Claves de mentira, sin llavero, disco ni red.
enum AISettingsRenderCases {
    @MainActor static func all() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = []
        func add(_ name: String, _ provider: AIProvider = .claude, saved: Bool = true, draft: String = "",
                 status: AISettingsModel.Status = .idle, spent: Double = 0.42, both: Bool = false, whole: Bool = false,
                 server: MiniMaxServer = .international, plan: Bool = false) {
            let store = AIStore(directory: nil), keys = MemoryAIKeys()
            var config = store.config
            config.provider = provider
            config.minimaxServer = server
            store.config = config
            if saved, let key = try? APIKey(plan ? "sk-cp-inventada-7f3a" : "clave-inventada-7f3a") { try? keys.save(key, for: provider) }
            let model = AISettingsModel(store: store, keys: keys, draft: draft, status: status, spent: spent) { _, _ in }
            let view = AISettingsView(model: model, height: whole ? 800 : AISettingsView.size.height)
            cases.append(("ajustes-ia-\(name)", AnyView(view.renderAppearance(dark: false))))
            if both { cases.append(("ajustes-ia-\(name)-oscuro", AnyView(view.renderAppearance(dark: true)))) }
        }

        add("sin-clave", saved: false, spent: 0, both: true)
        add("con-clave", status: .good("Funciona."), both: true)
        add("comprobando", saved: false, draft: "clave-inventada-7f3a", status: .checking)
        add("clave-mala", saved: false, draft: "clave-inventada-0000", status: .bad("Esa clave no es válida. No se ha guardado."))
        add("minimax", .minimax, both: true)
        add("entera", status: .good("Funciona."), both: true, whole: true)
        add("tope", spent: 5.01, whole: true)
        add("minimax-entera", .minimax, status: .good("Funciona."), whole: true)
        add("minimax-china", .minimax, status: .good("Funciona."), both: true, whole: true, server: .china)
        add("minimax-sin-saldo", .minimax, status: .bad(AIError.noBalance.errorDescription ?? ""), both: true, whole: true, server: .china)
        add("minimax-plan", .minimax, spent: 0.03, both: true, whole: true, server: .china, plan: true)
        for server in MiniMaxServer.allCases {
            let text = AIError.keyNotRecognized(server).errorDescription ?? ""
            add("minimax-clave-mala-\(server.rawValue)", .minimax, saved: false, draft: "clave-inventada-0000",
                status: .bad("\(text) No se ha guardado."), server: server)
        }
        return cases
    }
}
