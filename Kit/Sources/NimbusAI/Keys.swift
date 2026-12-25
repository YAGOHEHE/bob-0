import Foundation
import Security

/// Una clave que no se deja imprimir: cualquier descripción enseña solo el final.
public struct APIKey: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let value: String

    public init(_ text: String) throws {
        let v = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Va en una cabecera: nada de espacios, saltos ni caracteres raros.
        guard v.count >= 8, v.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }) else { throw AIError.badKeyFormat }
        value = v
    }

    /// De una suscripción de MiniMax: las preguntas gastan la cuota del plan y no se cobran una a una.
    public var isPlanKey: Bool { value.hasPrefix("sk-cp-") }
    /// La clave entera, solo para llevarla de un aparato a otro. No se enseña ni se apunta en ningún sitio.
    public var secret: String { value }
    public var masked: String { "••••" + value.suffix(4) }
    public var description: String { masked }
    public var debugDescription: String { masked }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// Una clave por proveedor.
public protocol AIKeyStoring: Sendable {
    func key(for provider: AIProvider) throws -> APIKey?
    func save(_ key: APIKey, for provider: AIProvider) throws
    func delete(for provider: AIProvider) throws
}

public struct SystemAIKeys: AIKeyStoring {
    private let service: String
    public init(service: String = "local.nimbus.app.ai") { self.service = service }

    /// El llavero «de protección de datos» es el que respeta WhenUnlockedThisDeviceOnly, pero solo lo tienen las apps firmadas
    /// con su identificador. Sin él se usa el llavero de inicio de sesión, que tampoco se sincroniza.
    private func queries(_ provider: AIProvider) -> (protected: [String: Any], login: [String: Any]) {
        let login: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: provider.rawValue]
        #if os(iOS)
        // En el iPad solo hay un llavero, y el grupo se dice siempre: el que leen los widgets no es este.
        let group = Bundle.main.object(forInfoDictionaryKey: "KeychainGroup") as? String ?? "sin-grupo"
        let own = login.merging([kSecAttrAccessGroup as String: group]) { $1 }
        return (own, own)
        #else
        return (login.merging([kSecUseDataProtectionKeychain as String: true]) { $1 }, login)
        #endif
    }

    public func key(for provider: AIProvider) throws -> APIKey? {
        let q = queries(provider)
        var out: CFTypeRef?
        func copy(_ query: [String: Any]) -> OSStatus {
            SecItemCopyMatching(query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 } as CFDictionary, &out)
        }
        var status = copy(q.protected)
        // Sin permiso para el primero, la lectura puede decir solo «no está»: se mira en los dos.
        if status == errSecMissingEntitlement || status == errSecItemNotFound { status = copy(q.login) }
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw AIError.keychain(status) }
        return try APIKey(String(decoding: data, as: UTF8.self))
    }

    public func save(_ key: APIKey, for provider: AIProvider) throws {
        let q = queries(provider)
        let value: [String: Any] = [kSecValueData as String: Data(key.value.utf8)]
        func put(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus {
            let updated = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            return updated == errSecItemNotFound ? SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil) : updated
        }
        var status = put(q.protected, value.merging([kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 })
        if status == errSecMissingEntitlement { status = put(q.login, value) }
        guard status == errSecSuccess else { throw AIError.keychain(status) }
    }

    public func delete(for provider: AIProvider) throws {
        let q = queries(provider)
        for query in [q.protected, q.login] {
            let status = SecItemDelete(query as CFDictionary)
            guard [errSecSuccess, errSecItemNotFound, errSecMissingEntitlement].contains(status) else { throw AIError.keychain(status) }
        }
    }
}

/// Para pruebas y para dibujar la interfaz sin tocar el llavero.
public final class MemoryAIKeys: AIKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [AIProvider: APIKey] = [:]
    public init() {}
    public func key(for p: AIProvider) throws -> APIKey? { lock.withLock { keys[p] } }
    public func save(_ key: APIKey, for p: AIProvider) throws { lock.withLock { keys[p] = key } }
    public func delete(for p: AIProvider) throws { lock.withLock { keys[p] = nil } }
}
