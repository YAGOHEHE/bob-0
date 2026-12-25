import Foundation

/// JSON en una carpeta. Un archivo que no se entiende cuenta como si no existiera.
public struct FileStore: Storing {
    public let directory: URL
    /// La hora con la que se apunta cada cambio para juntarlo con otro aparato.
    let now: @Sendable () -> Date
    public init(directory: URL, now: @escaping @Sendable () -> Date = { Date() }) { self.directory = directory; self.now = now }

    private enum File: String {
        case snapshot, settings, notices, widget, work, sync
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
    public func loadSettings() -> AppSettings {
        var settings: AppSettings = load(.settings) ?? AppSettings()
        // Sin hora: del contador de antes, o de haber vuelto un tiempo a una versión anterior.
        if settings.courses.contains(where: { $0.doneAt == nil }), let known = loadLedger().progress {
            let written = (try? FileManager.default.attributesOfItem(atPath: url(.settings).path))?[.modificationDate] as? Date
            for i in settings.courses.indices {
                guard let progress = known[settings.courses[i].id.uuidString] else { continue }
                settings.courses[i].recallProgress(progress, writtenAt: written ?? now())
            }
        }
        return settings
    }
    public func save(_ s: AppSettings) throws {
        let old = loadSettings()
        try write(s, .settings)
        note(SyncLedger.facts(old), SyncLedger.facts(s), courses: s.courses)
    }
    public func loadShownNotices() -> Set<String> { load(.notices) ?? [] }
    public func saveShownNotices(_ ids: Set<String>) throws { try write(ids, .notices) }
    public func loadWidgetDeck() -> WidgetDeck? { load(.widget) }
    public func save(_ deck: WidgetDeck) throws { try write(deck, .widget) }
    public func loadWork() -> WorkBook { load(.work) ?? WorkBook() }
    public func save(_ w: WorkBook) throws {
        let old = loadWork()
        try write(w, .work)
        note(SyncLedger.facts(old), SyncLedger.facts(w))
    }
    /// Última vez que se tocó el Mac, para saludar también tras apagarlo.
    public func loadLastSeen() -> Date? { load(.lastSeen) }
    public func saveLastSeen(_ d: Date) throws { try write(d, .lastSeen) }

    public func eraseAccountData() throws {
        try eraseReadings()
        try forgetWork()
        // En la carpeta que comparten la app y los widgets: lo pulsado sin apuntar y las fotos del cielo.
        WidgetInbox(group: directory).clear()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] where name.hasPrefix("cielo-") && name.hasSuffix(".png") {
            try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }
    /// Borra el cuaderno sin que cuente como borrado por la persona: en el otro aparato se queda.
    public func forgetWork() throws {
        try erase([.work])
        var ledger = loadLedger()
        ledger.forgetWork()
        // Sin nada que recordar, no queda ni el archivo.
        if ledger == SyncLedger() { try erase([.sync]) } else { try save(ledger) }
    }

    func loadLedger() -> SyncLedger { load(.sync) ?? SyncLedger() }
    func save(_ ledger: SyncLedger) throws { try write(ledger, .sync) }
    /// Guarda lo juntado con otro aparato, sin apuntarlo como hecho ahora: las horas ya vienen en `ledger`.
    func replace(settings: AppSettings, work: WorkBook, ledger: SyncLedger) throws {
        try write(work, .work)
        try write(settings, .settings)
        var ledger = ledger
        _ = ledger.record(settings.courses)
        try save(ledger)
    }

    // Si no se puede apuntar, lo guardado vale igual.
    private func note(_ old: [String: SyncLedger.Fact], _ new: [String: SyncLedger.Fact], courses: [Course]? = nil) {
        var ledger = loadLedger()
        let changed = ledger.record(from: old, to: new, now: now())
        if courses.map({ ledger.record($0) }) == true || changed { try? save(ledger) }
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
            #if os(iOS)
            // Lo leído no va a las copias de seguridad del iPad: se vuelve a leer.
            if f == .snapshot {
                var saved = url(f), values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? saved.setResourceValues(values)
            }
            #endif
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
    }
}
