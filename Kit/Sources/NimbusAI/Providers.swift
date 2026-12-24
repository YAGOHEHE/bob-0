import Foundation

/// Lo que la persona puede permitir que se envíe.
public enum AIData: String, Codable, Sendable, CaseIterable { case calendar, tasks, courses, mail }

/// Precio en USD por millón de tokens, comprobado el 23-12-2026.
/// La web china de MiniMax cobra en yuanes (M4 5 y 20, M3.1-Flash 1 y 4): la cuenta en USD es la misma, aproximada.
public struct AIModel: Sendable, Hashable, Identifiable {
    public let id: String
    public let inputPrice: Double
    public let outputPrice: Double
    /// Si la petición es rechazada, el servidor puede pasarla a otro modelo.
    public let serverFallback: Bool
    /// Una palabra para elegir, en Ajustes.
    public internal(set) var hint = ""
    /// Cuánto piensa en lo cotidiano. Los modelos pequeños de MiniMax contestan mejor pensando algo más.
    var everydayEffort = "low"

    func effort(for kind: AskKind) -> String { kind == .everyday ? everydayEffort : "medium" }
}

/// MiniMax tiene dos webs, con cuentas y claves separadas: una clave solo vale en la suya.
public enum MiniMaxServer: String, Codable, Sendable, CaseIterable {
    case international, china
    public var domain: String { self == .china ? "minimax.cn" : "minimax.io" }
}

/// Todo lo que distingue a un proveedor de otro. El cliente es uno solo.
public enum AIProvider: String, Codable, Sendable, CaseIterable {
    case claude, minimax

    public struct Spec: Sendable {
        public let name: String
        public let base: URL
        /// El primero es el que viene puesto.
        public let models: [AIModel]
        /// A los que el servidor puede pasar una petición rechazada. No se ofrecen; solo sirven para cobrarlos bien.
        let relays: [AIModel]
        public let defaultData: Set<AIData>
        public let keyPage: URL
        public let privacyPage: URL
        /// Aparte solo si lo que se dice del uso de los datos está en las condiciones y no en la de privacidad.
        public let termsPage: URL?
        /// Donde está la clave del plan, si es otra que la normal y se sabe la dirección.
        public var planPage: URL? = nil
    }

    /// La de la web internacional. Lo que dependa del servidor elegido se pide con `AIConfig.spec(for:)`.
    public var spec: Spec { spec(server: .international) }

    /// El servidor solo cambia algo en MiniMax.
    public func spec(server: MiniMaxServer) -> Spec {
        switch self {
        case .claude:
            Spec(name: "Claude", base: URL(string: "https://api.anthropic.com")!,
                 models: [AIModel(id: "claude-sonnet-5-6", inputPrice: 2, outputPrice: 10, serverFallback: true, hint: "Equilibrado"),
                          AIModel(id: "claude-opus-5-6", inputPrice: 4, outputPrice: 20, serverFallback: true, hint: "El más capaz, gasta más"),
                          AIModel(id: "claude-haiku-5-5", inputPrice: 0.10, outputPrice: 0.50, serverFallback: false, hint: "El que menos gasta")],
                 relays: [("claude-opus-5-5", 4, 20), ("claude-opus-5", 5, 25), ("claude-opus-4-8", 5, 25), ("claude-sonnet-5-5", 2, 10), ("claude-sonnet-5", 2, 10)]
                    .map { AIModel(id: $0.0, inputPrice: $0.1, outputPrice: $0.2, serverFallback: false) },
                 defaultData: Set(AIData.allCases),
                 keyPage: URL(string: "https://platform.claude.com")!,
                 privacyPage: URL(string: "https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training")!,
                 termsPage: nil)
        case .minimax:
            // El primero es el de fábrica: para cambiarlo, basta con reordenar.
            // En la última prueba real, DeepSeek-Flash fue el que menos se equivocó de los dos intermedios.
            // Su tarifa es 0,15 y 0,60 en horas valle y 0,30 y 1,20 en horas punta (mañanas de China, de lunes a viernes):
            // se cuenta la alta, para que el tope nunca se quede corto.
            Spec(name: "MiniMax", base: URL(string: "https://api.\(server.domain)/anthropic")!,
                 models: [AIModel(id: "DeepSeek-Flash", inputPrice: 0.30, outputPrice: 1.20, serverFallback: false,
                                  hint: "Equilibrado, de DeepSeek", everydayEffort: "medium"),
                          AIModel(id: "MiniMax-M3.1-Flash", inputPrice: 0.15, outputPrice: 0.60, serverFallback: false,
                                  hint: "El que menos gasta", everydayEffort: "medium"),
                          AIModel(id: "MiniMax-M4", inputPrice: 0.80, outputPrice: 3.10, serverFallback: false, hint: "El más capaz, gasta más")],
                 relays: [],
                 // Puede usar lo que recibe para mejorar sus servicios: los correos, solo si la persona los enciende.
                 defaultData: [.calendar, .tasks, .courses],
                 keyPage: URL(string: "https://platform.\(server.domain)")!,
                 privacyPage: URL(string: "https://platform.\(server.domain)/protocol/privacy-policy")!,
                 // La web china llama de otra forma a sus condiciones.
                 termsPage: URL(string: "https://platform.\(server.domain)/protocol/\(server == .china ? "user-agreement" : "terms-of-service")")!,
                 planPage: server == .china ? URL(string: "https://platform.minimax.cn/console/plan")! : nil)
        }
    }

    /// Un modelo que no está en las tablas se cuenta al precio más caro que se conoce.
    func price(of model: String) -> AIModel {
        let known = spec.models + spec.relays
        return known.first { $0.id == model } ?? known.max { $0.outputPrice < $1.outputPrice }!
    }
}

/// Lo elegido en la pestaña «IA». Las claves no van aquí.
public struct AIConfig: Codable, Sendable, Equatable {
    public var provider: AIProvider = .claude
    public var monthlyCapUSD: Double = 5
    public var minimaxServer: MiniMaxServer = .international
    private var models: [String: String] = [:]
    private var data: [String: Set<AIData>] = [:]
    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Un proveedor o una fuente que esta versión no conoce se ignora; lo demás se queda como estaba.
        provider = try c.decodeIfPresent(String.self, forKey: .provider).flatMap(AIProvider.init) ?? .claude
        monthlyCapUSD = try c.decodeIfPresent(Double.self, forKey: .monthlyCapUSD) ?? 5
        minimaxServer = try c.decodeIfPresent(String.self, forKey: .minimaxServer).flatMap(MiniMaxServer.init) ?? .international
        models = try c.decodeIfPresent([String: String].self, forKey: .models) ?? [:]
        data = (try c.decodeIfPresent([String: [String]].self, forKey: .data) ?? [:]).mapValues { Set($0.compactMap(AIData.init)) }
    }

    public func spec(for p: AIProvider) -> AIProvider.Spec { p.spec(server: minimaxServer) }
    public func model(for p: AIProvider) -> AIModel { p.spec.models.first { $0.id == models[p.rawValue] } ?? p.spec.models[0] }
    public mutating func setModel(_ id: String, for p: AIProvider) { models[p.rawValue] = id }
    public func allowed(for p: AIProvider) -> Set<AIData> { data[p.rawValue] ?? p.spec.defaultData }
    public mutating func allow(_ d: AIData, _ on: Bool, for p: AIProvider) {
        var set = allowed(for: p)
        if on { set.insert(d) } else { set.remove(d) }
        data[p.rawValue] = set
    }
}
