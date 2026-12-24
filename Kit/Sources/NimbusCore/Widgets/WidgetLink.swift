import CryptoKit
import Foundation

/// A dónde lleva pulsar un widget. Son los únicos enlaces que entiende la app, y ninguno hace nada: solo llevan a un sitio.
/// Los puede abrir cualquiera (una página web también), así que nunca preguntan a la IA, envían ni apuntan.
public enum WidgetLink: Codable, Sendable, Hashable {
    case window, today, week, courses, weather, ask
    case course(UUID)
    /// Una de las preguntas que se contestan en el Mac.
    case question(QuestionPiece.Key)
    /// Abre la respuesta a ese correo, sin enviarla. `key`: `WidgetLink.key(for:)`.
    case reply(key: String)

    public var url: URL {
        var path = ["nimbus://panel"]
        switch self {
        case .window: break
        case .today: path.append("hoy")
        case .week: path.append("semana")
        case .courses: path.append("cursos")
        case .weather: path.append("tiempo")
        case .ask: path.append("preguntar")
        case .course(let id): path += ["cursos", id.uuidString]
        case .question(let key): path += ["preguntar", key.rawValue]
        case .reply(let key): path += ["responder", key]
        }
        return URL(string: path.joined(separator: "/"))!
    }

    /// Nil para todo lo que no sea exactamente uno de los de arriba.
    public init?(_ url: URL) {
        let text = url.absoluteString, root = "nimbus://panel"
        guard text.count <= 120, text == root || text.hasPrefix(root + "/") else { return nil }
        let parts = text.dropFirst(root.count).split(separator: "/", omittingEmptySubsequences: false).dropFirst().map(String.init)
        switch (parts.count, parts.first) {
        case (0, _): self = .window
        case (1, "hoy"): self = .today
        case (1, "semana"): self = .week
        case (1, "cursos"): self = .courses
        case (1, "tiempo"): self = .weather
        case (1, "preguntar"): self = .ask
        case (2, "cursos"):
            guard let id = UUID(uuidString: parts[1]) else { return nil }
            self = .course(id)
        case (2, "preguntar"):
            guard let key = QuestionPiece.Key(rawValue: parts[1]) else { return nil }
            self = .question(key)
        case (2, "responder"):
            guard parts[1].count == 16, parts[1].allSatisfy({ "0123456789abcdef".contains($0) }) else { return nil }
            self = .reply(key: parts[1])
        default: return nil
        }
    }

    /// El identificador de Google no sale de la app: el widget lleva esta huella y la app busca de quién es.
    public static func key(for id: String) -> String {
        SHA256.hash(data: Data("widget:\(id)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}
