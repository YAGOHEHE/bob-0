import Foundation
import NimbusCore
import Security

// En el iPad la app y los widgets no comparten carpeta: se pasan las cosas por el grupo compartido del llavero.
// Ahí solo va lo que los widgets enseñan y lo pulsado en ellos; ningún secreto.

protocol ShelfStoring {
    /// Nil si no está. Lanza si no se ha podido mirar, que no es lo mismo.
    func read(_ account: String) throws -> Data?
    func write(_ account: String, _ data: Data) throws
    func delete(_ account: String)
    func accounts() throws -> [String]
}

struct WidgetShelf {
    /// Con 200 KB probados en el widget real; a trozos para no depender de cuánto admite uno solo.
    static let chunk = 90_000
    static let limit = 2_000_000

    var store: any ShelfStoring

    private struct Head: Codable { var stamp: String; var chunks: Int; var bytes: Int }

    private static let head = "deck", part = "deck.", press = "press."

    // MARK: El mazo

    /// Primero los trozos nuevos, después la cabecera que los nombra y al final fuera los viejos: quien lee nunca ve uno a medias.
    func publish(_ deck: Data) throws {
        guard deck.count <= Self.limit else { return }
        let stamp = UUID().uuidString
        let count = (deck.count + Self.chunk - 1) / Self.chunk
        for i in 0..<count {
            let from = deck.startIndex + i * Self.chunk
            try store.write("\(Self.part)\(stamp).\(i)", deck.subdata(in: from..<min(deck.endIndex, from + Self.chunk)))
        }
        try store.write(Self.head, try JSONEncoder().encode(Head(stamp: stamp, chunks: count, bytes: deck.count)))
        for account in try store.accounts() where account.hasPrefix(Self.part) && !account.hasPrefix(Self.part + stamp) { store.delete(account) }
    }

    func deck() throws -> Data? {
        // Si la app lo cambia mientras se lee, la segunda vez ya está entero.
        for _ in 0..<2 {
            guard let data = try store.read(Self.head) else { return nil }
            guard let head = try? JSONDecoder().decode(Head.self, from: data), head.bytes <= Self.limit, (0...64).contains(head.chunks) else { return nil }
            var whole = Data()
            for i in 0..<head.chunks {
                guard let piece = try store.read("\(Self.part)\(head.stamp).\(i)") else { break }
                whole.append(piece)
            }
            if whole.count == head.bytes { return whole }
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    // MARK: Lo pulsado

    func send(_ action: WidgetAction) throws {
        try store.write(Self.press + action.id.uuidString, try JSONEncoder().encode(action))
    }

    func presses() throws -> [WidgetAction] {
        try store.accounts().filter { $0.hasPrefix(Self.press) }.compactMap { account in
            guard let data = try store.read(account), let action = try? JSONDecoder().decode(WidgetAction.self, from: data),
                  account == Self.press + action.id.uuidString else { return nil }
            return action
        }
    }

    func remove(_ ids: some Sequence<UUID>) {
        for id in ids { store.delete(Self.press + id.uuidString) }
    }

    /// Todo fuera.
    func clear() {
        for account in (try? store.accounts()) ?? [] { store.delete(account) }
    }

    // MARK: La carpeta de la extensión

    /// Deja en `folder` lo que hay en el llavero. Si no se puede mirar (antes del primer desbloqueo), se queda como estaba.
    func mirror(into folder: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        Self.keepOutOfBackups(folder)
        let file = folder.appendingPathComponent("widget.json", isDirectory: false)
        do {
            if let data = try deck() { try data.write(to: file, options: .atomic) } else { try? fm.removeItem(at: file) }
            // La carpeta antes que el llavero: lo pulsado mientras tanto llega primero a este y no se toma por recogido.
            let inbox = WidgetInbox(group: folder), here = inbox.pending().map(\.id), waiting = try presses()
            let ids = Set(waiting.map(\.id))
            // La app ya se ha llevado las que faltan.
            inbox.remove(here.filter { !ids.contains($0) })
            for action in waiting where !inbox.holds(action.id) { try inbox.drop(action) }
        } catch {}
    }

    /// Lo leído no va a las copias de seguridad.
    static func keepOutOfBackups(_ folder: URL) {
        var folder = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }
}

/// El lado de la app: publica el mazo y recoge lo pulsado en su propia carpeta, donde `WidgetPublisher` lo espera.
final class WidgetCourier {
    let shelf: WidgetShelf
    let folder: URL
    /// Las que ya están en la carpeta: cuando su archivo desaparezca, sobran en el llavero.
    private var delivered: Set<UUID> = []

    init(shelf: WidgetShelf, folder: URL) {
        self.shelf = shelf
        self.folder = folder
    }

    private var deckFile: URL { folder.appendingPathComponent("widget.json", isDirectory: false) }

    /// Al arrancar. El llavero sobrevive a borrar la app: sin carpeta, lo que haya en él es de la instalación anterior.
    func start() {
        guard FileManager.default.fileExists(atPath: folder.path) else {
            shelf.clear()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            return WidgetShelf.keepOutOfBackups(folder)
        }
        WidgetShelf.keepOutOfBackups(folder)
        // Lo pulsado con la app cerrada, en la carpeta antes de que arranque.
        collect()
    }

    /// Tras cada guardado: el mazo al llavero y fuera de él lo que la app ya ha dado por visto.
    func publish() {
        if let data = try? Data(contentsOf: deckFile) { try? shelf.publish(data) }
        let inbox = WidgetInbox(group: folder)
        let done = delivered.filter { !inbox.holds($0) }
        shelf.remove(done)
        delivered.subtract(done)
    }

    /// Verdadero si ha llegado algo que apuntar.
    @discardableResult
    func collect() -> Bool {
        guard let waiting = try? shelf.presses(), !waiting.isEmpty else { return false }
        let inbox = WidgetInbox(group: folder)
        let applied = Set((try? Data(contentsOf: deckFile)).flatMap { try? JSONDecoder().decode(WidgetDeck.self, from: $0) }?.applied ?? [])
        var arrived = false
        for action in waiting {
            if inbox.holds(action.id) { delivered.insert(action.id) }
            // Ya sumada y guardada antes de que la app pudiera borrarla del llavero.
            else if applied.contains(action.id) { shelf.remove([action.id]) }
            else if (try? inbox.drop(action)) != nil { delivered.insert(action.id); arrived = true }
        }
        return arrived
    }
}

/// El llavero de verdad, siempre diciendo el grupo: sin él, lo guardado caería en el propio de la app.
struct KeychainShelf: ShelfStoring {
    var group: String
    var service = "io.github.yagohehe.bob0.widgets"

    /// El grupo compartido que dice el Info.plist. Nil donde no lo hay (el Mac).
    static func shared() -> KeychainShelf? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "KeychainSharedGroup") as? String, !group.isEmpty else { return nil }
        return KeychainShelf(group: group)
    }

    struct Failure: Error { var status: OSStatus }

    private func query(_ account: String? = nil) -> [CFString: Any] {
        var query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccessGroup: group,
                                      kSecUseDataProtectionKeychain: true]
        if let account { query[kSecAttrAccount] = account }
        return query
    }

    func read(_ account: String) throws -> Data? {
        var query = query(account), result: CFTypeRef?
        query[kSecReturnData] = true
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure(status: status) }
        return result as? Data
    }

    func write(_ account: String, _ data: Data) throws {
        // Los widgets se rehacen también con el iPad bloqueado.
        let new: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query(account) as CFDictionary, new as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query(account).merging(new) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func delete(_ account: String) { SecItemDelete(query(account) as CFDictionary) }

    func accounts() throws -> [String] {
        var query = query(), result: CFTypeRef?
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitAll
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw Failure(status: status) }
        return (result as? [[CFString: Any]] ?? []).compactMap { $0[kSecAttrAccount] as? String }
    }
}
