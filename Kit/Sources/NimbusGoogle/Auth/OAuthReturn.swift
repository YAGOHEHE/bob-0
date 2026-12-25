import Foundation

/// Lo que dice la vuelta de Google, llegue al servidor local del Mac o a la sesión web del iPad.
enum OAuthReturn: Equatable {
    case code(String)
    /// El `error` que manda Google, ya limpio.
    case refused(String)
    /// No trae el `state` de este intento, o no trae ni código ni error.
    case invalid

    static func read(_ items: [URLQueryItem], state: String) -> OAuthReturn {
        var query: [String: String] = [:]
        for item in items { query[item.name] = item.value }
        guard query["state"] == state else { return .invalid }
        if let error = query["error"] { return .refused(String(error.filter { $0.isASCII && ($0.isLetter || $0 == "_") }.prefix(60))) }
        guard let code = query["code"], !code.isEmpty else { return .invalid }
        return .code(code)
    }
}
