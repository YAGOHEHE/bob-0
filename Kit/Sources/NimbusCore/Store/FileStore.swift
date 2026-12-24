import Foundation

/// JSON en una carpeta. Un archivo que no se entiende cuenta como si no existiera.
public struct FileStore: Storing {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    private enum File: String {
        case snapshot, settings, notices, widget, work
        case lastSeen = "last-seen"
    }
    private func url(_ f: File) -> URL { directory.appendingPathComponent(f.rawValue + ".json", isDirectory: false) }

    public func loadSnapshot() -> Snapshot? { load(.snapshot) }
    /// El extracto de los correos es el principio del cuerpo: no llega nunca al disco.
    public func save(_ s: Snapshot) throws {
        var s = s
        for i in s.mails.indices { s.mails[i].snippet = "" }
        try write(s, .snapshot)
    }
    public func loadSettings() -> AppSettings { load(.settings) ?? AppSettings() }
    public func save(_ s: AppSettings) throws { try write(s, .settings) }
    public func loadShownNotices() -> Set<String> { load(.notices) ?? [] }
    public func saveShownNotices(_ ids: Set<String>) throws { try write(ids, .notices) }
    public func loadWidgetDeck() -> WidgetDeck? { load(.widget) }
    public func save(_ deck: WidgetDeck) throws { try write(deck, .widget) }
    public func loadWork() -> WorkBook { load(.work) ?? WorkBook() }
    public func save(_ w: WorkBook) throws { try write(w, .work) }
    /// Última vez que se tocó el Mac, para saludar también tras apagarlo.
    public func loadLastSeen() -> Date? { load(.lastSeen) }
    public func saveLastSeen(_ d: Date) throws { try write(d, .lastSeen) }

    public func eraseAccountData() throws {
        try eraseReadings()
        try erase([.work])
        // En la carpeta que comparten la app y los widgets: lo pulsado sin apuntar y las fotos del cielo.
        WidgetInbox(group: directory).clear()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] where name.hasPrefix("cielo-") && name.hasSuffix(".png") {
            try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }
    /// Solo lo leído de las cuentas: se conserva lo que la persona ha decidido en la app.
    public func eraseReadings() throws { try erase([.snapshot, .widget, .notices]) }

    private func erase(_ files: [File]) throws {
        for f in files {
            do { try FileManager.default.removeItem(at: url(f)) }
            catch CocoaError.fileNoSuchFile {}
        }
    }

    private func load<T: Decodable>(_ f: File) -> T? {
        guard let data = try? Data(contentsOf: url(f)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // El temporal nace ya con 0600 y se renombra encima: el archivo nunca está a medias ni abierto a otros.
    private func write<T: Encodable>(_ value: T, _ f: File) throws {
        let data = try JSONEncoder().encode(value)
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temp = directory.appendingPathComponent(".\(UUID().uuidString).tmp", isDirectory: false)
        do {
            guard fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
            guard rename(temp.path, url(f).path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
    }
}
