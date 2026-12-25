import Foundation

/// Lo que se pulsa en un widget y tiene que apuntar la app.
public struct WidgetAction: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: Codable, Sendable, Hashable {
        case lessonDone(UUID)
        /// Deshace la pulsación `of`.
        case lessonUndone(UUID, of: UUID)
    }
    public var id: UUID
    public var kind: Kind
    public var at: Date
    public init(id: UUID = UUID(), kind: Kind, at: Date) { self.id = id; self.kind = kind; self.at = at }
}

extension Sequence where Element == WidgetAction {
    /// Por hora, y «Deshacer» siempre después de la que deshace, aunque compartan la hora y su id ordene antes.
    func inOrder() -> [WidgetAction] {
        let times = Dictionary(map { ($0.id, $0.at) }, uniquingKeysWith: { a, _ in a })
        func place(_ a: WidgetAction) -> (Date, Int, String) {
            if case .lessonUndone(_, let of) = a.kind { return (Swift.max(a.at, times[of] ?? a.at), 1, a.id.uuidString) }
            return (a.at, 0, a.id.uuidString)
        }
        return sorted { place($0) < place($1) }
    }
}

/// Un archivo por pulsación, en la carpeta que comparten: así ninguno de los dos pisa lo del otro.
public struct WidgetInbox: Sendable {
    /// El aviso entre procesos. No lleva nada dentro: la app solo mira la carpeta.
    public static let notification = "local.nimbus.widgets.pulsado"
    public let directory: URL
    /// `group`: la carpeta del grupo de la app.
    public init(group: URL) { directory = group.appendingPathComponent("pulsaciones", isDirectory: true) }
    /// Más vieja que esto ya no se apunta. En el iPad puede pasar mucho más sin que se abra la app.
    #if os(iOS)
    static let maximumAge: TimeInterval = 60 * 86400
    #else
    static let maximumAge: TimeInterval = 7 * 86400
    #endif

    private func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".json", isDirectory: false) }

    /// Escribe el archivo de una vez, con permisos 0600.
    public func drop(_ action: WidgetAction) throws {
        let data = try JSONEncoder().encode(action)
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temp = directory.appendingPathComponent(".\(UUID().uuidString).tmp", isDirectory: false)
        guard fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]),
              rename(temp.path, file(action.id).path) == 0 else {
            try? fm.removeItem(at: temp)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// Por hora. Lo que no se entiende o tiene más de 7 días se borra y no cuenta.
    public func pending() -> [WidgetAction] { pending(now: Date()) }

    func pending(now: Date) -> [WidgetAction] {
        let fm = FileManager.default
        var found: [WidgetAction] = []
        for name in (try? fm.contentsOfDirectory(atPath: directory.path)) ?? [] {
            let url = directory.appendingPathComponent(name)
            let attributes = try? fm.attributesOfItem(atPath: url.path)
            // Un temporal puede estar escribiéndose ahora mismo: solo sobra si es viejo.
            if name.hasPrefix(".") {
                if let written = attributes?[.modificationDate] as? Date, now.timeIntervalSince(written) > Self.maximumAge { try? fm.removeItem(at: url) }
                continue
            }
            guard attributes?[.type] as? FileAttributeType == .typeRegular, (attributes?[.size] as? Int ?? .max) <= 4096,
                  let data = try? Data(contentsOf: url), let action = try? JSONDecoder().decode(WidgetAction.self, from: data),
                  // Con otro nombre, `remove` no la encontraría y se apuntaría una y otra vez.
                  url.lastPathComponent == file(action.id).lastPathComponent, now.timeIntervalSince(action.at) <= Self.maximumAge else {
                try? fm.removeItem(at: url)
                continue
            }
            found.append(action)
        }
        return found.inOrder()
    }

    /// Si esa pulsación sigue en la carpeta.
    public func holds(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: file(id).path) }

    public func remove(_ ids: some Sequence<UUID>) {
        for id in ids { try? FileManager.default.removeItem(at: file(id)) }
    }

    public func clear() { try? FileManager.default.removeItem(at: directory) }
}
