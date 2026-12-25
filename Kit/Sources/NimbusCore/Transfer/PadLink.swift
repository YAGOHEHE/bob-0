import Foundation

/// Lo que este Mac sabe de su iPad. Es de cada aparato: no viaja en los ajustes compartidos.
public struct PadLink: Codable, Sendable, Hashable {
    /// El identificador del cliente de Google de tipo iOS.
    public var clientID: String?
    /// Cuándo se llevaron las cosas por última vez. Nil: no hay iPad.
    public var sentAt: Date?
    /// De qué proveedores de IA ha viajado la clave: si se pierde el iPad, hay que anularlas.
    public var sentKeys: [String] = []
    public init(clientID: String? = nil, sentAt: Date? = nil, sentKeys: [String] = []) {
        self.clientID = clientID; self.sentAt = sentAt; self.sentKeys = sentKeys
    }

    // Un campo nuevo no puede romper lo guardado.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        clientID = try? c.decodeIfPresent(String.self, forKey: .clientID)
        sentAt = try? c.decodeIfPresent(Date.self, forKey: .sentAt)
        sentKeys = (try? c.decodeIfPresent([String].self, forKey: .sentKeys)) ?? []
    }

    /// El identificador pegado, limpio. Nil si no tiene la forma de uno de Google.
    public static func clientID(pasted text: String) -> String? {
        let id = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = ".apps.googleusercontent.com"
        guard id.hasSuffix(suffix), id.count > suffix.count,
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") }) else { return nil }
        return id
    }
}
