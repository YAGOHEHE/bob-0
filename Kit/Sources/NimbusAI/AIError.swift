import Foundation

/// Ningún caso lleva texto del servidor, claves ni contenido: se puede enseñar y registrar.
public enum AIError: Error, Equatable, LocalizedError {
    case noKey, badKeyFormat, invalidKey, forbidden, noCredit
    case tooManyRequests(retryAfter: Int?)
    case serviceDown, offline, connectionLost, cutOff, truncated, refused
    case capReached(Double)
    case rejected(status: Int)
    case badResponse, keychain(Int32)
    case keyNotRecognized(MiniMaxServer), planQuota
    /// MiniMax: la clave normal gasta el saldo de la cuenta aunque haya un plan contratado, y no queda.
    case noBalance
    case modelNotInPlan

    /// En MiniMax, una clave rechazada suele ser de la otra web, y «sin saldo» quiere decir cosas distintas según la clave.
    public func naming(_ provider: AIProvider, _ server: MiniMaxServer, isPlanKey: Bool = false) -> AIError {
        guard provider == .minimax else { return self }
        return switch self {
        case .invalidKey: .keyNotRecognized(server)
        case .noCredit: isPlanKey ? .planQuota : .noBalance
        default: self
        }
    }

    public var errorDescription: String? {
        switch self {
        case .noKey: "Falta la clave. Ponla en Ajustes, en la pestaña IA."
        case .badKeyFormat: "Eso no parece una clave. Cópiala entera, sin espacios."
        case .invalidKey: "La clave no es válida. Revísala en Ajustes."
        case .forbidden: "Esa clave no tiene permiso para esto."
        case .noCredit: "No queda saldo en la cuenta de la IA. Recárgalo en su web."
        case .tooManyRequests(let s): "Demasiadas peticiones seguidas. Prueba \(s.map { "dentro de \($0) s" } ?? "en un rato")."
        case .serviceDown: "El servicio de la IA no responde. Prueba más tarde."
        case .offline: "No hay conexión a internet."
        case .connectionLost: "Se ha perdido la conexión antes de recibir la respuesta. Puede que la pregunta se haya cobrado."
        case .cutOff: "La respuesta se ha cortado a medias. Pregunta otra vez."
        case .truncated: "La respuesta era demasiado larga y se ha cortado. Pide algo más concreto."
        case .refused: "La IA se ha negado a contestar esto."
        case .capReached(let cap): "Has llegado al tope de gasto de este mes (\(cap.formatted(.number.locale(Locale(identifier: "es_ES")))) USD). Puedes subirlo en Ajustes."
        case .rejected(let status): "La IA no ha aceptado la petición (error \(status))."
        case .badResponse: "La IA ha respondido algo que no entiendo."
        case .keychain(let status): "No he podido usar el llavero (error \(status))."
        case .keyNotRecognized(let server):
            "MiniMax no reconoce esta clave en \(server.domain). Si la creaste en la web \(server == .china ? "internacional, elige minimax.io" : "china, elige minimax.cn")."
        case .noBalance: "Esta clave gasta el saldo de tu cuenta, y no queda. Si tienes un plan de MiniMax, pega la clave del plan: empieza por «sk-cp-»."
        case .modelNotInPlan: "Tu plan de MiniMax no incluye este modelo. Elige otro en Ajustes."
        case .planQuota: "Se ha acabado la cuota de tu plan de MiniMax. Se recupera sola con el tiempo."
        }
    }
}
