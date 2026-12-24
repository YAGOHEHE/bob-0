import Foundation

/// Ajustes de la IA y gasto del mes, en JSON. Del gasto solo se guardan el mes, el total y cuántas preguntas.
public final class AIStore: @unchecked Sendable {
    // Cada campo se lee por separado: que falte uno (otra versión de la app) no borra los demás.
    struct Spend: Codable, Equatable {
        var month = ""; var usd: Double = 0; var questions = 0
        init(month: String = "") { self.month = month }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            month = try c.decodeIfPresent(String.self, forKey: .month) ?? ""
            usd = try c.decodeIfPresent(Double.self, forKey: .usd) ?? 0
            questions = try c.decodeIfPresent(Int.self, forKey: .questions) ?? 0
        }
    }
    private struct Saved: Codable {
        var config = AIConfig(); var spend = Spend()
        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            config = try c.decodeIfPresent(AIConfig.self, forKey: .config) ?? AIConfig()
            spend = try c.decodeIfPresent(Spend.self, forKey: .spend) ?? Spend()
        }
    }

    private let file: URL?
    private let lock = NSLock()
    private var saved: Saved

    /// Sin carpeta no se guarda nada en disco.
    public init(directory: URL?) {
        file = directory?.appendingPathComponent("ai.json", isDirectory: false)
        saved = Saved()
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: file))
        } catch {
            // No se sabe qué había permitido: nada se envía hasta que se vuelva a marcar. El archivo se aparta, no se pierde.
            for p in AIProvider.allCases {
                for d in AIData.allCases { saved.config.allow(d, false, for: p) }
            }
            let aside = file.appendingPathExtension("ilegible")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: file, to: aside)
            write()
        }
    }

    public var config: AIConfig {
        get { lock.withLock { saved.config } }
        set { lock.withLock { saved.config = newValue; write() } }
    }

    public func spentUSD(now: Date, calendar: Calendar) -> Double {
        lock.withLock { saved.spend.month == Self.month(now, calendar) ? saved.spend.usd : 0 }
    }

    func record(_ usd: Double, now: Date, calendar: Calendar) {
        lock.withLock {
            let month = Self.month(now, calendar)
            if saved.spend.month != month { saved.spend = Spend(month: month) }
            saved.spend.usd += usd
            saved.spend.questions += 1
            write()
        }
    }

    private static func month(_ d: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)"
    }

    // Si no se puede escribir, lo apuntado sigue valiendo mientras la app esté abierta.
    private func write() {
        guard let file, let data = try? JSONEncoder().encode(saved) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: file, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
