import Foundation

/// Los ajustes que la persona elige y que valen en cualquier aparato. Nada de muesca, mascota, Atoll ni arranque.
public struct SharedPreferences: Codable, Sendable, Hashable {
    public var userName: String
    public var agentName: String
    public var look: AppSettings.Look
    public var greetsOnReturn: Bool
    public var greetingHours: Double
    public var quietFrom: Int
    public var quietTo: Int

    public init(_ s: AppSettings) {
        userName = s.userName; agentName = s.agentName; look = s.look; greetsOnReturn = s.greetsOnReturn
        greetingHours = s.greetingHours; quietFrom = s.quietFrom; quietTo = s.quietTo
    }

    func apply(to s: inout AppSettings) {
        s.userName = userName; s.agentName = agentName; s.look = look; s.greetsOnReturn = greetsOnReturn
        s.greetingHours = greetingHours; s.quietFrom = quietFrom; s.quietTo = quietTo
    }
}

/// Lo que dos aparatos mantienen igual: cada cosa con la hora en que se dijo. Lo borrado va sin valor.
public struct SharedState: Codable, Sendable, Hashable {
    public struct Entry<Value: Codable & Sendable & Hashable>: Codable, Sendable, Hashable {
        public var at: Date
        public var value: Value?
        public init(at: Date, value: Value?) { self.at = at; self.value = value }
    }
    public struct CourseRecord: Codable, Sendable, Hashable {
        public var course: Course
        /// El sitio en la lista de quien lo manda, para un aparato que no lo tenía.
        public var position: Int
    }

    public var done: [String: Entry<Date>] = [:]
    public var snoozed: [String: Entry<Date>] = [:]
    public var handled: [String: Entry<Date>] = [:]
    public var answered: [String: Entry<Date>] = [:]
    public var attempts: [String: Entry<SendAttempt>] = [:]
    public var reserved: [String: Entry<WorkBlock>] = [:]
    public var courses: [String: Entry<CourseRecord>] = [:]
    public var settled: [String: Entry<Bool>] = [:]
    public var preferences: Entry<SharedPreferences>?
    public init() {}

    // MARK: Leer y aplicar

    init(settings: AppSettings, work: WorkBook, ledger: SyncLedger) {
        typealias Kind = SyncLedger.Kind
        /// Lo que hay, con su hora, más lo que consta como borrado.
        func entries<V: Codable & Sendable & Hashable>(_ kind: Kind, _ items: [String: V], unstamped: (V) -> Date) -> [String: Entry<V>] {
            var out: [String: Entry<V>] = [:]
            let prefix = kind.key("")
            for (key, stamp) in ledger.stamps where stamp.gone && key.hasPrefix(prefix) {
                out[String(key.dropFirst(prefix.count))] = Entry(at: stamp.at, value: nil)
            }
            for (id, value) in items {
                let stamp = ledger.stamps[kind.key(id)]
                out[id] = Entry(at: stamp.flatMap { $0.gone ? nil : $0.at } ?? unstamped(value), value: value)
            }
            return out
        }
        done = entries(.done, work.done) { $0 }
        snoozed = entries(.snoozed, work.snoozed) { _ in .distantPast }
        handled = entries(.handled, work.handled) { $0 }
        answered = entries(.answered, work.answered) { $0 }
        attempts = entries(.attempts, work.attempts) { $0.at }
        reserved = entries(.reserved, Dictionary(work.reserved.map { ($0.id, $0) }) { $1 }) { _ in .distantPast }
        let records = settings.courses.enumerated().map { ($1.id.uuidString, CourseRecord(course: $1, position: $0)) }
        courses = entries(.course, Dictionary(records) { a, _ in a }) { _ in .distantPast }
        settled = entries(.settled, Dictionary(settings.settledCourses.map { ($0, true) }) { $1 }) { _ in .distantPast }
        preferences = Entry(at: ledger.stamps[Kind.preferences.key("")]?.at ?? .distantPast, value: SharedPreferences(settings))
    }

    /// Las horas de todo, para apuntarlas tal como vienen.
    func stamps() -> [String: SyncLedger.Stamp] {
        var out: [String: SyncLedger.Stamp] = [:]
        func add<V>(_ kind: SyncLedger.Kind, _ entries: [String: Entry<V>]) {
            for (id, e) in entries { out[kind.key(id)] = .init(at: e.at, gone: e.value == nil) }
        }
        add(.done, done); add(.snoozed, snoozed); add(.handled, handled); add(.answered, answered)
        add(.attempts, attempts); add(.reserved, reserved); add(.course, courses); add(.settled, settled)
        if let preferences { add(.preferences, ["": preferences]) }
        return out
    }

    /// Deja los ajustes y el cuaderno como dice este estado. Lo que no viaja (borradores, tarea en marcha,
    /// minutos calculados, mascota…) se queda como estaba.
    func apply(to settings: inout AppSettings, work: inout WorkBook) {
        func values<V>(_ entries: [String: Entry<V>]) -> [String: V] { entries.compactMapValues(\.value) }
        work.done = values(done)
        work.snoozed = values(snoozed)
        work.handled = values(handled)
        work.answered = values(answered)
        // Lo que consta como enviado ya no está en duda.
        let sent = work.answered
        work.attempts = values(attempts).filter { id, attempt in sent[id].map { $0 < attempt.at } ?? true }
        // Lo que ya salió o está en duda desde el otro no se vuelve a ofrecer como sin enviar.
        let doubtful = work.attempts
        work.unsent = work.unsent?.filter { id, _ in sent[id] == nil && doubtful[id] == nil }
        if work.unsent?.isEmpty == true { work.unsent = nil }
        work.reserved = values(reserved).values.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        if let session = work.session, work.done[session.taskID] != nil { work.session = nil }

        // Los de aquí conservan su orden; los nuevos van detrás, en el orden en que venían.
        var records = values(courses)
        var list = settings.courses.compactMap { records.removeValue(forKey: $0.id.uuidString)?.course }
        list += records.sorted { ($0.value.position, $0.key) < ($1.value.position, $1.key) }.map(\.value.course)
        for i in list.indices {
            list[i].setDone(min(list[i].doneLessons, max(0, list[i].totalLessons)), at: list[i].doneAt ?? .distantPast, byHand: false)
            // Lo contado desde un widget ya no se puede restar encima de lo que ha llegado.
            if let old = settings.courses.first(where: { $0.id == list[i].id }), old.doneLessons != list[i].doneLessons {
                settings.lock(settings.appliedPresses, of: list[i].id)
            }
        }
        settings.courses = list

        for (name, entry) in settled.sorted(by: { ($0.value.at, $0.key) < ($1.value.at, $1.key) }) {
            if entry.value == nil { settings.forgetSettled(name) }
            else if !settings.settledCourses.contains(name) { settings.settle(name) }
        }
        preferences?.value?.apply(to: &settings)
    }

    // MARK: Juntar

    /// Juntar dos aparatos. Por elemento gana lo último; el avance, por su propia regla (`Course.joinProgress`).
    /// Da igual el orden y repetirlo no cambia nada. Lo borrado hace más de 30 días se olvida.
    public func joined(with other: SharedState, now: Date) -> SharedState {
        func join<V>(_ a: [String: Entry<V>], _ b: [String: Entry<V>]) -> [String: Entry<V>] {
            a.merging(b) { Self.last($0, $1) }
                .filter { $0.value.value != nil || now.timeIntervalSince($0.value.at) <= SyncLedger.memory }
        }
        var out = SharedState()
        out.done = join(done, other.done)
        out.snoozed = join(snoozed, other.snoozed)
        out.handled = join(handled, other.handled)
        out.answered = join(answered, other.answered)
        out.attempts = join(attempts, other.attempts)
        out.reserved = join(reserved, other.reserved)
        out.settled = join(settled, other.settled)
        out.courses = courses.merging(other.courses) { Self.lastCourse($0, $1) }
            .filter { $0.value.value != nil || now.timeIntervalSince($0.value.at) <= SyncLedger.memory }
        if let a = preferences, let b = other.preferences { out.preferences = Self.lastPreferences(a, b) }
        else { out.preferences = preferences ?? other.preferences }
        return out
    }

    /// A la misma hora gana lo que existe y, entre dos, un desempate fijo: así el orden no importa.
    private static func last<V>(_ a: Entry<V>, _ b: Entry<V>) -> Entry<V> {
        if a.at != b.at { return a.at > b.at ? a : b }
        guard let x = a.value else { return b }
        guard let y = b.value else { return a }
        return canonical(x).lexicographicallyPrecedes(canonical(y)) ? b : a
    }

    private static func lastCourse(_ a: Entry<CourseRecord>, _ b: Entry<CourseRecord>) -> Entry<CourseRecord> {
        guard var x = a.value, var y = b.value else {
            // Borrado contra presente: apuntar una lección también es «lo último que se hizo».
            func touched(_ e: Entry<CourseRecord>) -> Date { max(e.at, e.value?.course.doneAt ?? e.at) }
            if touched(a) != touched(b) { return touched(a) > touched(b) ? a : b }
            return a.value == nil ? b : a
        }
        let other = y.course
        y.course.joinProgress(of: x.course)
        x.course.joinProgress(of: other)
        // La definición se elige sin mirar el avance, que ya va juntado en las dos.
        if a.at != b.at { return a.at > b.at ? Entry(at: a.at, value: x) : Entry(at: b.at, value: y) }
        let first = canonical(CourseRecord(course: x.course.definition, position: x.position))
        let second = canonical(CourseRecord(course: y.course.definition, position: y.position))
        return Entry(at: a.at, value: first.lexicographicallyPrecedes(second) ? y : x)
    }

    /// Sin hora en ninguno, mandan los que se han tocado sobre los de fábrica.
    private static func lastPreferences(_ a: Entry<SharedPreferences>, _ b: Entry<SharedPreferences>) -> Entry<SharedPreferences> {
        if a.at == b.at {
            let factory = SharedPreferences(AppSettings())
            if a.value == factory, b.value != factory, b.value != nil { return b }
            if b.value == factory, a.value != factory, a.value != nil { return a }
        }
        return last(a, b)
    }
}
