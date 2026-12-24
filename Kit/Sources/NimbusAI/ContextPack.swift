import Foundation
import NimbusCore

/// Un rato reservado en la app, que no está en ningún calendario de Google. Viaja como evento, pero su título es de otra
/// fuente (una tarea o un curso) y solo sale si esa fuente también está permitida.
public enum ReservedTime {
    /// Ningún calendario de Google se llama así.
    private static let prefix = "local.reserved."

    public static func event(id: String, title: String, start: Date, end: Date, titleFrom: AIData) -> DayEvent {
        DayEvent(id: "reserved:\(id)", title: title, start: start, end: end, calendarID: prefix + titleFrom.rawValue)
    }

    static func titleSource(of event: DayEvent) -> AIData? {
        event.calendarID.hasPrefix(prefix) ? AIData(rawValue: String(event.calendarID.dropFirst(prefix.count))) : nil
    }
}

/// Lo que se envía de una vez. La lista que se enseña y el texto que sale se calculan de los mismos elementos.
public struct ContextPack: Sendable, Equatable {
    public enum Kind: String, Sendable { case event, task, course, mail, gap }

    public struct Item: Sendable, Hashable {
        public let kind: Kind
        /// Identificador corto que ve la IA. Los de Google no salen.
        public let alias: String
        public let fields: [String: String]
        /// Lo que sigue es para comprobar las propuestas y no se envía.
        let ref: String
        var deadline: Date?
        var isInvitation = false
        /// De qué otra fuente lleva algo, además de la suya.
        var borrowed: AIData?

        var line: String {
            var all = fields
            all["tipo"] = ["event": "evento", "task": "tarea", "course": "curso", "mail": "correo", "gap": "hueco libre"][kind.rawValue]
            if !alias.isEmpty { all["id"] = alias }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return String(decoding: (try? encoder.encode(all)) ?? Data(), as: UTF8.self)
        }
    }

    /// Una pregunta anterior resumida, al empezar un hilo nuevo.
    public struct Exchange: Sendable, Equatable {
        public let question: String
        public let answer: String
        let sources: Set<AIData>
    }

    public internal(set) var items: [Item] = []
    /// Lo que la IA tiene que saber que falta.
    public internal(set) var notes: [String] = []
    public internal(set) var previous: [Exchange] = []
    /// Preguntas anteriores de esta conversación que se reenvían enteras, con sus respuestas.
    public internal(set) var earlierTurns = 0
    var gaps: [DateInterval] = []

    /// Exactamente lo que sale hacia la IA.
    public var serialized: String {
        var out = ""
        if !previous.isEmpty {
            out += "<resumen>\n" + previous.map { "Pregunta: \(Privacy.fence($0.question))\nRespuesta: \(Privacy.fence($0.answer))" }.joined(separator: "\n") + "\n</resumen>\n"
        }
        out += "<datos>\n" + (notes + items.map(\.line)).joined(separator: "\n") + "\n</datos>"
        return out
    }

    /// «1 correo y 2 eventos».
    public var summary: String {
        let names: [(Kind, String, String)] = [(.mail, "correo", "correos"), (.event, "evento", "eventos"), (.task, "tarea", "tareas"), (.course, "curso", "cursos")]
        var parts = names.compactMap { kind, one, many -> String? in
            let n = Set(items.filter { $0.kind == kind }.map(\.alias)).count
            return n == 0 ? nil : "\(n) \(n == 1 ? one : many)"
        }
        if items.contains(where: { $0.kind == .gap }) { parts.append("tus huecos libres") }
        if earlierTurns > 0 { parts.append(earlierTurns == 1 ? "la pregunta anterior con su respuesta" : "las \(earlierTurns) preguntas anteriores con sus respuestas") }
        if !previous.isEmpty { parts.append(previous.count == 1 ? "el resumen de 1 pregunta anterior" : "el resumen de \(previous.count) preguntas anteriores") }
        guard let last = parts.last else { return "Solo tu pregunta" }
        return parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " y " + last
    }

    var sources: Set<AIData> {
        Set(items.map { switch $0.kind { case .event, .gap: .calendar; case .task: .tasks; case .course: .courses; case .mail: .mail } })
            // Un resumen que arrastre el título de una tarea no puede seguir viajando al apagar «Tareas».
            .union(items.compactMap(\.borrowed))
    }

    /// Une lo de varios envíos del mismo hilo sin repetir líneas.
    mutating func add(_ other: ContextPack) {
        items += other.items.filter { !items.contains($0) }
        notes += other.notes.filter { !notes.contains($0) }
        previous += other.previous.filter { !previous.contains($0) }
    }
}

/// Los alias no cambian mientras dura la conversación.
struct Aliases {
    private var known: [String: String] = [:]
    private var next: [String: Int] = [:]

    mutating func alias(_ prefix: String, _ ref: String) -> String {
        if let a = known[prefix + ref] { return a }
        next[prefix, default: 0] += 1
        let a = "\(prefix)\(next[prefix]!)"
        known[prefix + ref] = a
        return a
    }
}

enum Privacy {
    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let addresses = [
        regex(#"(?i)\b[a-z][a-z0-9+.\-]*://\S+"#),
        regex(#"(?i)\b(?:mailto|tel|skype|javascript|data):\S+"#),
        // Con la parte de delante entre comillas, con espacios y todo.
        regex(#""[^"\n]*"[@＠][^\s<>,;]+"#),
        regex(#"[^\s<>()\[\]{}"',;:]+[@＠][^\s<>()\[\]{}"',;:]+"#),
        regex(#"(?i)\bwww\.\S+"#),
        regex(#"(?i)\b(?:[\p{L}0-9\-]+\.)+\p{L}{2,}(?::\d+)?/\S*"#),
        regex(#"\b(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?(?:/\S*)?"#),
    ]
    /// Dominios sueltos: las terminaciones corrientes que el detector del sistema puede no conocer.
    private static let domains = regex(#"(?i)\b(?:[\p{L}0-9\-]+\.)+(?:com|net|org|edu|es|io|ly|me|us|co|app|dev|info|link|xyz|top|shop|click|icu|vip|live|store|club|online|site|ai|cat)\b"#)
    /// Cualquier cosa con forma de dominio. Demasiado estricto para lo leído; para lo que propone la IA, no.
    private static let anyDomain = regex(#"\b(?:[\p{L}0-9\-]+\.)*[\p{L}0-9\-]{2,}\.\p{L}{2,}\b"#)
    private static let detector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    private static func replace(_ r: NSRegularExpression, in s: String) -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: r.pattern.contains("@") ? "[dirección]" : "[enlace]")
    }

    /// Sin `bareDomains` se dejan los dominios sueltos: un nombre como «Booking.com» no es un enlace.
    static func clean(_ s: String, bareDomains: Bool = true) -> String {
        var text = addresses.reduce(s) { replace($1, in: $0) }
        guard bareDomains else { return text }
        text = replace(domains, in: text)
        for m in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(m.range, in: text) else { continue }
            text.replaceSubrange(range, with: m.url?.scheme == "mailto" ? "[dirección]" : "[enlace]")
        }
        return text
    }

    /// Para lo que escribe la IA: ni enlaces, ni direcciones, ni nada que lo parezca.
    static func hasAddresses(_ s: String) -> Bool {
        clean(s) != s || anyDomain.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Nada de lo leído puede cerrar el bloque de datos.
    static func fence(_ s: String) -> String { s.replacingOccurrences(of: "<", with: "‹").replacingOccurrences(of: ">", with: "›") }

    /// Sin direcciones ni enlaces, y recortado después, para no dejar media dirección.
    static func field(_ s: String, limit: Int = 200, bareDomains: Bool = true) -> String { String(fence(clean(s, bareDomains: bareDomains)).prefix(limit)) }
}

struct ContextBuilder {
    var now: Date
    var calendar: Calendar

    static let days = 7, maxEvents = 50, maxTasks = 20, maxCourses = 10, maxMails = 10, snippet = 600
    /// Lo que se envía de un curso sin lecciones, y con lo que se reconoce luego.
    static let unlisted = "no están apuntadas"

    func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = calendar; f.timeZone = calendar.timeZone; f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: d)
    }

    func pack(_ s: Snapshot, courses: [Course], allowed: Set<AIData>, aliases: inout Aliases) -> ContextPack {
        var pack = ContextPack()
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: Self.days, to: today)!
        if s.isSample { pack.notes.append("Son datos de ejemplo, inventados.") }

        let names: [AIData: String] = [.calendar: "calendario", .tasks: "tareas", .courses: "cursos", .mail: "correos"]
        let off = AIData.allCases.filter { !allowed.contains($0) }.map { names[$0]! }
        if !off.isEmpty { pack.notes.append("No tienes permiso para ver: \(off.joined(separator: ", ")).") }
        for (data, source) in [(AIData.calendar, Source.calendar), (.tasks, .classroom), (.mail, .gmail)] where allowed.contains(data) && s.statuses[source]?.state != .ok {
            pack.notes.append("No se ha podido leer del todo: \(names[data]!). Lo que falte de ahí no significa que no exista.")
        }

        if allowed.contains(.calendar) {
            let events = s.events.filter { $0.response != .declined && $0.start < end && ($0.end > today || $0.start >= today) }
                .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
            if events.count > Self.maxEvents { pack.notes.append("Hay \(events.count - Self.maxEvents) eventos más que no se envían.") }
            for e in events.prefix(Self.maxEvents) {
                var title = Privacy.field(e.title), borrowed: AIData?
                if let source = ReservedTime.titleSource(of: e) {
                    if allowed.contains(source) { (title, borrowed) = ("Reservado: \(title)", source) } else { title = "Reservado" }
                }
                var f = ["título": title, "inicio": stamp(e.start), "fin": stamp(e.end)]
                if e.isAllDay { f["todo el día"] = "sí" }
                if !e.isBusy { f["ocupa"] = "no" }
                if e.response == .needsAction { f["respuesta"] = "invitación sin responder" }
                if e.response == .tentative { f["respuesta"] = "quizá" }
                if let place = e.location, !place.isEmpty { f["lugar"] = Privacy.field(place, limit: 100) }
                pack.items.append(.init(kind: .event, alias: aliases.alias("E", e.calendarID + "|" + e.id), fields: f, ref: e.id,
                                        deadline: e.start, isInvitation: e.response == .needsAction && e.end > now, borrowed: borrowed))
            }
            // Con el calendario a medias, lo que parece libre puede no estarlo: ni se envían huecos ni se admiten bloques.
            if s.statuses[.calendar]?.state == .ok { addGaps(s, to: &pack) }
            else { pack.notes.append("Sin el calendario entero no se sabe qué huecos hay: no propongas bloques.") }
        }

        if allowed.contains(.tasks) {
            let since = calendar.date(byAdding: .day, value: -7, to: now)!
            let tasks = s.assignments.filter { $0.state == .pending && ($0.due.map { $0 >= since } ?? true) }
                .sorted { ($0.due ?? .distantFuture, $0.id) < ($1.due ?? .distantFuture, $1.id) }
            if tasks.count > Self.maxTasks { pack.notes.append("Hay \(tasks.count - Self.maxTasks) tareas más que no se envían.") }
            for a in tasks.prefix(Self.maxTasks) {
                var f = ["título": Privacy.field(a.title), "asignatura": Privacy.field(a.courseName, limit: 100), "plazo": a.due.map(stamp) ?? "sin fecha"]
                if let due = a.due, due < now { f["estado"] = "vencida sin entregar" }
                pack.items.append(.init(kind: .task, alias: aliases.alias("T", a.courseID + "|" + a.id), fields: f, ref: a.id, deadline: a.due))
            }
        }

        if allowed.contains(.courses) {
            var settings = AppSettings()
            settings.courses = courses
            for c in courses.prefix(Self.maxCourses) {
                let (units, unit) = c.isPlan ? ("sesiones", "sesión") : ("lecciones", "lección")
                var f = ["nombre": Privacy.field(c.name), "\(units) hechas": c.totalLessons > 0 ? "\(c.doneLessons) de \(c.totalLessons)" : Self.unlisted, "minutos por \(unit)": "\(c.minutesPerLesson)"]
                // De un plan solo salen el paso de ahora y el siguiente, nunca el plan entero.
                if let now = c.planNext {
                    f["toca"] = Privacy.field(now.title)
                    if !now.practice.isEmpty { f["práctica"] = Privacy.field(now.practice) }
                    if let after = c.planAfter { f["después"] = Privacy.field(after.title) }
                }
                if let plan = settings.coveringPlan(of: c) { f["incluido en el plan"] = Privacy.field(plan.name) }
                if c.isPaused { f["en pausa"] = "sí" }
                if let d = c.suggestedDate { f["fecha orientativa"] = stamp(d) }
                pack.items.append(.init(kind: .course, alias: aliases.alias("C", c.id.uuidString), fields: f, ref: c.id.uuidString))
            }
        }

        if allowed.contains(.mail) { addMails(s, to: &pack, aliases: &aliases) }
        return pack
    }

    /// Los huecos los calcula NimbusCore, día a día. Sin el calendario entero no hay ninguno.
    static func gaps(_ s: Snapshot, from now: Date, calendar: Calendar) -> [DateInterval] {
        guard s.statuses[.calendar]?.state == .ok else { return [] }
        return DayPlanner().plan(s, settings: AppSettings(), now: now, calendar: calendar).gaps.map { DateInterval(start: $0.start, end: $0.end) }
    }

    private func addGaps(_ s: Snapshot, to pack: inout ContextPack) {
        // Redondeado al cuarto siguiente: así los datos no cambian a cada minuto.
        let start = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 900).rounded(.up) * 900)
        for day in 0..<Self.days {
            let midnight = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now))!
            if day == 0 && !calendar.isDate(start, inSameDayAs: now) { continue }
            for gap in Self.gaps(s, from: day == 0 ? start : midnight, calendar: calendar) {
                pack.gaps.append(gap)
                pack.items.append(.init(kind: .gap, alias: "", fields: ["inicio": stamp(gap.start), "fin": stamp(gap.end)], ref: ""))
            }
        }
    }

    private func addMails(_ s: Snapshot, to pack: inout ContextPack, aliases: inout Aliases) {
        let waiting = Set(DayPlanner().plan(s, settings: AppSettings(), now: now, calendar: calendar).attention
            .filter { $0.kind == .mail }.map { String($0.id.dropFirst("mail:".count)) })
        let since = calendar.date(byAdding: .day, value: -14, to: now)!
        var threads = Set<String>()
        // Primero los que te esperan; después, los directos más recientes.
        let mails = s.mails.filter { waiting.contains($0.id) || ($0.isDirect && !$0.isBulk && $0.date >= since) }
            .sorted { (waiting.contains($0.id) ? 0 : 1, -$0.date.timeIntervalSince1970, $0.id) < (waiting.contains($1.id) ? 0 : 1, -$1.date.timeIntervalSince1970, $1.id) }
            .filter { threads.insert($0.threadID).inserted }
        if mails.count > Self.maxMails { pack.notes.append("Hay \(mails.count - Self.maxMails) correos más que no se envían.") }
        for m in mails.prefix(Self.maxMails) {
            // Sin nombre no se manda la dirección en su lugar. Lo que escribe la persona (se pone en copia) no lleva el suyo.
            let name = m.isLastFromMe ? "la propia persona" : m.fromName.isEmpty || m.fromName.contains("@") ? "(sin nombre)" : Privacy.field(m.fromName, limit: 100, bareDomains: false)
            var f = ["de": name, "asunto": Privacy.field(m.subject), "fragmento": Privacy.field(m.snippet, limit: Self.snippet), "fecha": stamp(m.date)]
            if m.isUnread { f["sin leer"] = "sí" }
            if waiting.contains(m.id) { f["espera respuesta"] = "sí" }
            pack.items.append(.init(kind: .mail, alias: aliases.alias("M", m.threadID), fields: f, ref: m.id))
        }
    }
}
