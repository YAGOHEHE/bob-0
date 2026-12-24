import Foundation
import Security

/// Dónde viven los secretos. Detrás de un protocolo para probar sin tocar el llavero de nadie.
public protocol KeychainStoring: Sendable {
    /// Nil si no hay nada guardado. Un fallo del llavero se lanza: no es lo mismo que «no hay».
    func read(_ account: String) throws -> Data?
    func write(_ data: Data, account: String) throws
    /// Borrar algo que no existe no es un error.
    func delete(_ account: String) throws
}

public struct KeychainError: Error, Equatable, LocalizedError {
    public let status: OSStatus
    public init(status: OSStatus) { self.status = status }
    public var errorDescription: String? { "No he podido usar el llavero (error \(status))." }
}

/// El llavero del sistema, con contraseñas genéricas.
public struct SystemKeychain: KeychainStoring {
    private let service: String
    public init(service: String = "local.nimbus.app.google") { self.service = service }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    public func read(_ account: String) throws -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw KeychainError(status: status) }
        return data
    }

    public func write(_ data: Data, account: String) throws {
        let value = [kSecValueData as String: data]
        var status = SecItemUpdate(query(account) as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(account).merging(value) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func delete(_ account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

/// Para pruebas y para dibujar la interfaz sin tocar el llavero.
public final class MemoryKeychain: KeychainStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data]
    public init(_ items: [String: Data] = [:]) { self.items = items }

    public func read(_ account: String) throws -> Data? { lock.withLock { items[account] } }
    public func write(_ data: Data, account: String) throws { lock.withLock { items[account] = data } }
    public func delete(_ account: String) throws { lock.withLock { items[account] = nil } }
}
