import Foundation

/// Cuándo se tocó cada cosa por última vez, y qué se ha borrado. Lo apunta `FileStore` al guardar, comparando
/// con lo de antes, así que quien cambia el cuaderno o los ajustes no tiene que hacer nada.
struct SyncLedger: Codable, Hashable {
    struct Stamp: Codable, Hashable {
        var at: Date
        var gone = false
    }
    /// Por «clase/identificador».
    var stamps: [String: Stamp] = [:]
    /// Los traspasos ya abiertos aquí, para no abrir dos veces el mismo archivo.
    var received: [UUID] = []
    static let maximumReceived = 100
    /// El último avance de cada curso que guardó esta versión, por si otra de antes escribe luego los ajustes sin las horas.
    var progress: [String: Course.Progress]?
    /// Cuánto se recuerda lo borrado, y desde cuándo quitar algo es limpieza y no una decisión.
    static let memory: TimeInterval = 30 * 24 * 3600

    enum Kind: String, CaseIterable {
        case done, snoozed, handled, answered, attempts, reserved, course, settled, preferences
        static let work: [Kind] = [.done, .snoozed, .handled, .answered, .attempts, .reserved]
        func key(_ id: String) -> String { "\(rawValue)/\(id)" }
    }

    /// Algo que hay ahora guardado.
    struct Fact: Equatable {
        var content: Data
        /// Desde esta hora, quitarlo es limpiar lo viejo y no se recuerda como borrado.
        var expires: Date?
    }

    static func facts(_ w: WorkBook) -> [String: Fact] {
        var out: [String: Fact] = [:]
        func add<V: Encodable>(_ kind: Kind, _ items: [String: V], expires: (V) -> Date) {
            for (id, value) in items { out[kind.key(id)] = Fact(content: canonical(value), expires: expires(value)) }
        }
        add(.done, w.done) { $0 + memory }
        add(.snoozed, w.snoozed) { $0 + memory }
        add(.handled, w.handled) { $0 + memory }
        add(.answered, w.answered) { $0 + memory }
        add(.attempts, w.attempts) { $0.at + memory }
        add(.reserved, Dictionary(w.reserved.map { ($0.id, $0) }) { $1 }) { $0.end }
        return out
    }

    static func facts(_ s: AppSettings) -> [String: Fact] {
        var out: [String: Fact] = [:]
        // El avance lleva su propia hora: aquí solo cuenta lo demás del curso.
        for c in s.courses { out[Kind.course.key(c.id.uuidString)] = Fact(content: canonical(c.definition)) }
        // Quitarlo no se recuerda: solo pasa al cambiar de cuenta o al deshacer en el momento.
        for name in s.settledCourses { out[Kind.settled.key(name)] = Fact(content: Data(), expires: .distantPast) }
        out[Kind.preferences.key("")] = Fact(content: canonical(SharedPreferences(s)))
        return out
    }

    /// Verdadero si ha cambiado algo.
    mutating func record(from old: [String: Fact], to new: [String: Fact], now: Date) -> Bool {
        var changed = false
        for (key, fact) in new where old[key]?.content != fact.content {
            stamps[key] = Stamp(at: now)
            changed = true
        }
        for (key, fact) in old where new[key] == nil {
            if let expires = fact.expires, expires <= now { stamps[key] = nil } else { stamps[key] = Stamp(at: now, gone: true) }
            changed = true
        }
        if changed { stamps = stamps.filter { !$0.value.gone || now.timeIntervalSince($0.value.at) <= Self.memory } }
        return changed
    }

    /// Verdadero si ha cambiado algo.
    mutating func record(_ courses: [Course]) -> Bool {
        let new = Dictionary(courses.map { ($0.id.uuidString, $0.recorded) }) { a, _ in a }
        guard new != progress ?? [:] else { return false }
        progress = new
        return true
    }

    mutating func forgetWork() {
        let prefixes = Kind.work.map { $0.key("") }
        stamps = stamps.filter { key, _ in !prefixes.contains { key.hasPrefix($0) } }
    }
}

/// Los mismos datos, siempre con los mismos bytes: para comparar y desempatar.
func canonical<V: Encodable>(_ value: V) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(value)) ?? Data()
}
