import NimbusAI
import NimbusCore
import SwiftUI

/// Preguntar: las sugerencias, sus respuestas y la conversación con la IA.
@MainActor enum AskScreen {
    /// El sitio de cada sugerencia en el montón y su tamaño: ahora, cursos, plan y lo que choca.
    static func pile(_ suggestions: [Suggestion]) -> [(Suggestion, slot: Int, scale: CGFloat)] {
        let scales: [Int: CGFloat] = [1: 1.14, 2: 1.02, 3: 0.98, 4: 0.98]
        var free = [1, 2, 3, 4], placed: [(Suggestion, slot: Int, scale: CGFloat)] = []
        for suggestion in suggestions.prefix(4) {
            let wanted = switch suggestion.kind { case .now: 1; case .course: 2; case .plan: 3; case .clash, .study: 4 }
            let slot = free.contains(wanted) ? wanted : free[0]
            free.removeAll { $0 == slot }
            placed.append((suggestion, slot, scales[slot] ?? 1))
        }
        return placed
    }

    static func scene(_ a: AssistantModel) -> AssistantScene {
        switch a.step {
        case .suggestions: suggestions(a)
        case .local(let kind): local(a, kind)
        case .thinking: thinking(a)
        case .answer: answer(a)
        case .sent: sent(a)
        case .failure(let error): failure(a, error)
        case .chooseAI: chooseAI(a)
        case .key(let provider): key(a, provider)
        case .web: web(a)
        case .reading: reading(a)
        case .ready: AssistantScene(key: "ready", kind: .ai, phrase: "Ya pienso con \(a.providerName).")
        case .myAI: myAI(a)
        case .removeKey: removeKey(a)
        }
    }

    private static func aiLinks(_ a: AssistantModel) -> [AssistantScene.Link] {
        guard a.isReady else { return [] }
        return [.init(title: "Pienso con \(a.providerName)") { a.step = .myAI }]
    }

    private static func pileStones(_ a: AssistantModel) -> [AssistantScene.Stone] {
        pile(a.window.suggestions).map { suggestion, slot, scale in
            AssistantScene.Stone(id: "q:" + suggestion.text, bottom: suggestion.text, tone: suggestion.tone, place: .pile(slot: slot, scale: scale)) {
                a.show(suggestion.kind)
            }
        }
    }

    private static func suggestions(_ a: AssistantModel) -> AssistantScene {
        AssistantScene(key: "ask", phrase: "¿Qué necesitas?", field: "Pregúntame algo", links: aiLinks(a), stones: pileStones(a))
    }

    // MARK: Sin IA

    private static func local(_ a: AssistantModel, _ kind: Suggestion.Kind) -> AssistantScene {
        let model = a.window
        // La respuesta depende de la hora: al cambiar el minuto se vuelve a escribir.
        _ = model.now
        let answer = model.answer(kind)
        var buttons = answer.buttons.enumerated().map { i, button in
            AssistantScene.Button(title: button.title, isPrimary: i == 0, isHappy: i == 0) {
                // Son «Luego», «Volver a Hoy» y «Volver a la tarea»: a Hoy, se viniera de donde se viniera.
                if case .none = button.action { model.go(.today) } else { model.perform(button.action) }
            }
        }
        if buttons.isEmpty { buttons = [.init(title: "Volver", isPrimary: true) { a.step = .suggestions }] }
        var slots = AssistantLayout.shoulderSlots
        // Dos cosas a la vez se pisan, como en el calendario.
        if case .clash = kind, answer.stones.count == 2 { slots[1] = (45.5, 0.94) }
        let stones = answer.stones.prefix(slots.count).enumerated().map { i, stone in
            // «García pregunta» son dos palabras, no una cifra y su rótulo.
            let isName = !stone.top.contains(where: \.isNumber)
            return AssistantScene.Stone(id: "s:\(i):" + stone.id, top: isName ? nil : stone.top, bottom: isName ? "\(stone.top)\n\(stone.bottom)" : stone.bottom, tone: stone.tone, isLoose: stone.isLoose,
                                 place: .shoulder(angle: slots[i].angle, scale: slots[i].scale, low: i == 1, inside: i == 2),
                                 label: "\(stone.top), \(stone.bottom)") {
                if stone.tone == .pink, let reply = answer.buttons.first(where: { if case .reply = $0.action { true } else { false } }) {
                    model.perform(reply.action)
                } else if case .course = kind {
                    model.go(.courses)
                } else if stone.isLoose, let show = answer.buttons.first(where: { if case .showWeek = $0.action { true } else { false } }) {
                    // Lo punteado se ve puesto en la semana, como con «Verlo antes».
                    model.perform(show.action)
                } else {
                    model.go(.week)
                }
            }
        }
        return AssistantScene(key: "local:\(kind)", phrase: AssistantText.tiedPhrase(answer.text), detail: answer.detail ?? "", buttons: buttons, field: "O pregúntame algo",
                              links: aiLinks(a), stones: stones, thread: answer.progress, takesReturn: true)
    }

    // MARK: Con IA

    private static func thinking(_ a: AssistantModel) -> AssistantScene {
        AssistantScene(key: "thinking", kind: .thinking, phrase: a.asked.count <= 90 ? a.asked : String(a.asked.prefix(89)) + "…",
                       buttons: [.init(title: "Parar") { a.cancel() }], isThinking: true)
    }

    private static func answer(_ a: AssistantModel) -> AssistantScene {
        guard let reply = a.reply else { return suggestions(a) }
        let parts = AssistantText.split(reply.text.isEmpty ? "Te propongo esto." : reply.text)
        var scene = AssistantScene(key: "answer:\(reply.text)", phrase: parts.phrase, detail: parts.rest, field: "O pregúntame algo")
        if !reply.proposals.isEmpty {
            scene.extra = .proposals(reply)
            // Con propuestas no cabe todo: la frase larga se lee en letra de leer.
            scene.kind = .list
        }
        if parts.phrase.isEmpty {
            scene.detail = ""
            scene.kind = .list
            if reply.proposals.isEmpty { scene.extra = .reading(parts.rest) } else { scene.detail = parts.rest }
        }
        if reply.discarded > 0 {
            let note = reply.discarded == 1 ? "He descartado una propuesta que no valía." : "He descartado \(reply.discarded) propuestas que no valían."
            scene.detail = scene.detail.isEmpty ? note : scene.detail + " " + note
        }
        scene.links = [.init(title: "Qué he enviado a \(reply.provider.spec.name)", short: "Qué he enviado", isExpanded: false) { a.showsRaw = false; a.step = .sent },
                       .init(title: "Empezar de nuevo") { a.startOver() }]
        scene.note = cost(reply.costUSD)
        // En pequeño no cabe: va al abrir «Qué he enviado».
        return scene
    }

    static func cost(_ usd: Double) -> String {
        guard usd >= 0.001 else { return "Menos de 0,001 USD" }
        return "Unos " + usd.formatted(.number.precision(.fractionLength(3)).locale(Locale(identifier: "es_ES"))) + " USD"
    }

    static func shortCost(_ usd: Double) -> String { usd >= 0.001 ? cost(usd).replacingOccurrences(of: "Unos ", with: "") : "< 0,001 USD" }

    private static func sent(_ a: AssistantModel) -> AssistantScene {
        guard let reply = a.reply else { return suggestions(a) }
        let summary = reply.sent.summary
        return AssistantScene(key: "sent\(a.showsRaw)", kind: .list, phrase: AssistantText.tiedPhrase(summary.prefix(1).uppercased() + summary.dropFirst() + "."),
                              extra: .sent(reply.sent, raw: a.showsRaw),
                              links: [.init(title: "Qué he enviado a \(reply.provider.spec.name)", short: "Cerrar", isExpanded: true) { a.step = .answer },
                                      .init(title: a.showsRaw ? "Ver en lista" : "Ver tal cual", short: a.showsRaw ? "En lista" : "Tal cual") { a.showsRaw.toggle() },
                                      .init(title: "Cambiar de IA", short: "Otra IA") { a.step = .myAI }],
                              note: cost(reply.costUSD), shortNote: shortCost(reply.costUSD))
    }

    /// Cada fallo, en palabras normales y con su salida. Nada se repite solo.
    private static func failure(_ a: AssistantModel, _ error: AIError) -> AssistantScene {
        let text = error.errorDescription ?? "No he podido preguntar."
        let parts = AssistantText.split(text)
        var scene = AssistantScene(key: "failure:\(text)", kind: .ai, phrase: parts.phrase.isEmpty ? "No he podido preguntar." : parts.phrase,
                                   detail: parts.phrase.isEmpty ? text : parts.rest, field: "O pregúntame algo")
        scene.isWorried = true
        let again = AssistantScene.Button(title: "Preguntar otra vez", isPrimary: true) { a.askAgain() }
        switch error {
        case .noKey, .invalidKey, .forbidden, .badKeyFormat, .keychain:
            scene.buttons = [.init(title: "Cambiar la clave", isPrimary: true) { a.changeKey() }]
        case .keyNotRecognized(let server):
            // Lo más probable es que sea de la otra web. No se prueba sola: la clave va a donde diga la persona.
            let next = other(server)
            scene.buttons = [.init(title: "Probar en \(next.domain)", isPrimary: true) { a.askAgain(on: next) },
                             .init(title: "Pegar otra") { a.changeKey() }]
        case .planQuota:
            scene.buttons = [again, .init(title: "Cambiar de IA") { a.step = .myAI }]
        case .noBalance:
            // Lo normal es tener un plan y haber copiado la otra clave.
            let spec = a.settings.config.spec(for: a.provider)
            scene.buttons = [.init(title: "Pegar otra clave", isPrimary: true) { a.changeKey() },
                             .init(title: "Abrir su web") { a.window.app.perform(.openURL(spec.planPage ?? spec.keyPage)) }]
        case .modelNotInPlan:
            scene.buttons = [.init(title: "Abrir Ajustes", isPrimary: true) { a.window.app.onOpenSettings(.ai) }, .init(title: "Preguntar otra vez") { a.askAgain() }]
        case .noCredit:
            let page = a.settings.config.spec(for: a.provider).keyPage
            scene.buttons = [.init(title: "Abrir su web", isPrimary: true) { a.window.app.perform(.openURL(page)) },
                             .init(title: "Cambiar de IA") { a.step = .myAI }]
        case .capReached:
            scene.buttons = [.init(title: "Abrir Ajustes", isPrimary: true) { a.window.app.onOpenSettings(.ai) },
                             .init(title: "Preguntar otra vez") { a.askAgain() }]
        case .refused, .truncated, .rejected:
            scene.buttons = [.init(title: "Volver", isPrimary: true) { a.step = .suggestions }]
        case .tooManyRequests, .serviceDown, .offline, .connectionLost, .cutOff, .badResponse:
            scene.buttons = [again]
        }
        return scene
    }

    // MARK: Conectar

    private static func chooseAI(_ a: AssistantModel) -> AssistantScene {
        AssistantScene(key: "ai", kind: .ai, phrase: "¿Con qué IA pienso?", extra: .providers, links: [.init(title: "Ahora no") { a.skipAI() }])
    }

    static func line(_ provider: AIProvider) -> String {
        switch provider {
        case .claude: "Por defecto, Anthropic no entrena con lo que envías."
        case .minimax: "Puede usar lo que envías para mejorar sus servicios."
        }
    }

    private static func other(_ provider: AIProvider) -> AIProvider { provider == .claude ? .minimax : .claude }

    private static func other(_ server: MiniMaxServer) -> MiniMaxServer { server == .china ? .international : .china }

    /// Cómo se llama cada web al elegirla.
    static func webName(_ server: MiniMaxServer) -> String { server == .china ? "\(server.domain) (China)" : server.domain }

    private static func web(_ a: AssistantModel) -> AssistantScene {
        AssistantScene(key: "web", kind: .ai, phrase: "¿En qué web tienes la cuenta?", extra: .servers, links: [.init(title: "Volver") { _ = a.escape() }])
    }

    private static func reading(_ a: AssistantModel) -> AssistantScene {
        AssistantScene(key: "reading", kind: .ai, phrase: "Un momento.", detail: keychain,
                       links: [.init(title: "Ahora no") { a.skipAI() }], isThinking: true)
    }

    private static func key(_ a: AssistantModel, _ provider: AIProvider) -> AssistantScene {
        let name = provider.spec.name, next = other(provider)
        let server = a.settings.config.minimaxServer, isMiniMax = provider == .minimax
        let getKey = AssistantScene.Link(title: "Conseguir una clave", short: "Conseguirla") {
            a.window.app.perform(.openURL(a.settings.config.spec(for: provider).keyPage))
        }
        if isMiniMax, let rejected = a.settings.rejectedServer {
            let elsewhere = other(rejected)
            var scene = AssistantScene(key: "rejected:\(rejected.rawValue)", kind: .ai, phrase: "MiniMax no reconoce esta clave en \(rejected.domain).",
                                       detail: "Puede que sea de \(webName(elsewhere)). No se ha guardado.",
                                       buttons: [.init(title: "Probar en \(elsewhere.domain)", isPrimary: true) { Task { await a.tryKey(on: elsewhere) } },
                                                 .init(title: "Pegar otra") { a.pasteAnotherKey() }])
            scene.isWorried = true
            return scene
        }
        let detail = a.keyProblem != nil ? "Pégala otra vez, entera."
            : !isMiniMax ? line(provider)
            : server == .china ? "De tu cuenta en \(webName(server)). Sus condiciones piden usarlo dentro de China continental."
            : "De tu cuenta en \(webName(server)). Tus correos solo se le envían si los enciendes en Ajustes."
        var links = [getKey]
        if isMiniMax {
            links.append(.init(title: "Cambiar a \(other(server).domain)", short: "Usar \(other(server).domain)") { a.use(other(server)) })
        }
        links.append(.init(title: "Mejor \(next.spec.name)", short: next.spec.name) { a.settings.draft = ""; a.choose(next) })
        return AssistantScene(key: "key:\(name):\(isMiniMax ? server.rawValue : "")", phrase: a.keyProblem ?? "Pega tu clave de \(name).", detail: detail,
                              extra: .key(name), links: links)
    }

    private static func myAI(_ a: AssistantModel) -> AssistantScene {
        if a.isReadingKey { return reading(a) }
        guard a.isReady, let saved = a.settings.savedKey else { return chooseAI(a) }
        let next = other(a.provider)
        return AssistantScene(key: "mine:\(a.providerName)", kind: .ai, phrase: "Pienso con \(a.providerName).", detail: "Tu clave acaba en \(saved.suffix(4)).",
                              buttons: [.init(title: "Cambiar a \(next.spec.name)", isPrimary: true) { a.choose(next) },
                                        .init(title: "Quitar la clave") { a.step = .removeKey }],
                              links: [.init(title: "Volver") { a.step = a.reply == nil ? .suggestions : .answer },
                                      .init(title: "Ajustes de IA") { a.window.app.onOpenSettings(.ai) }])
    }

    #if os(macOS)
    private static let keychain = "Estoy mirando tu clave en el llavero. Si macOS pide permiso, contéstale."
    private static let erased = "Se borra de este Mac."
    #else
    private static let keychain = "Estoy mirando tu clave en el llavero."
    private static let erased = "Se borra de este iPad."
    #endif

    private static func removeKey(_ a: AssistantModel) -> AssistantScene {
        AssistantScene(key: "remove", kind: .ai, phrase: "¿Quito la clave de \(a.providerName)?", detail: "\(erased) En su web sigue activa.",
                       buttons: [.init(title: "Quitar", isPrimary: true) { a.removeKey() }, .init(title: "Dejarla") { a.step = .myAI }])
    }
}
