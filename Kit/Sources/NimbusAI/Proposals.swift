import Foundation
import NimbusCore

/// Lo que la IA propone. La app lo enseña y no ejecuta nada por su cuenta.
public enum Proposal: Sendable, Equatable {
    case draftReply(mailID: String, text: String)
    case respondInvitation(eventID: String, accept: Bool)
    /// `forID` es la tarea, el curso o el evento para el que se reserva el rato.
    case calendarBlock(title: String, start: Date, end: Date, forID: String)
    case markDone(ContextPack.Kind, id: String)
}

enum Tools {
    private static func tool(_ name: String, _ description: String, _ properties: [String: String], values: [String: [String]] = [:]) -> JSONValue {
        let props = properties.mapValues { text -> JSONValue in .object(["type": .string("string"), "description": .string(text)]) }
        var all = props
        for (key, list) in values {
            guard case .object(var o) = all[key] else { continue }
            o["enum"] = .array(list.map { .string($0) })
            all[key] = .object(o)
        }
        return .object(["name": .string(name), "description": .string(description),
                        "input_schema": .object(["type": .string("object"), "properties": .object(all),
                                                 "required": .array(properties.keys.sorted().map { .string($0) })])])
    }

    /// Fijas durante toda la conversación: cambiarlas invalida el razonamiento ya devuelto.
    static let all: [JSONValue] = [
        tool("proponer_respuesta", "Propone el borrador de respuesta a un correo. No se envía.",
             ["correo": "id del correo, como M1", "texto": "el borrador, sin direcciones ni enlaces"]),
        tool("proponer_invitacion", "Propone aceptar o rechazar una invitación sin responder. No se responde.",
             ["evento": "id del evento, como E1", "respuesta": "aceptar o rechazar"], values: ["respuesta": ["aceptar", "rechazar"]]),
        tool("proponer_bloque", "Propone reservar un rato en el calendario, dentro de un hueco libre y antes del plazo. No se crea.",
             ["para": "id de la tarea, curso o evento, como T1", "inicio": "AAAA-MM-DD HH:MM", "fin": "AAAA-MM-DD HH:MM", "titulo": "nombre corto del bloque"]),
        tool("proponer_hecho", "Propone marcar como hecha una tarea, una lección de un curso o una sesión de un plan. No se marca.",
             ["cosa": "id de la tarea o del curso, como T1 o C1"]),
    ]

    static let lengths: ClosedRange<TimeInterval> = 15 * 60 ... 4 * 3600

    /// Comprueba cada propuesta contra lo enviado. Lo que no valga se descarta y se cuenta.
    /// `accepted` son los id de las llamadas que se van a enseñar.
    static func validate(_ blocks: [JSONValue], pack: ContextPack, now: Date, calendar: Calendar) -> (proposals: [Proposal], discarded: Int, accepted: Set<String>) {
        var proposals: [Proposal] = []
        var taken: [DateInterval] = []
        var seen = Set<String>()
        var accepted = Set<String>()
        var discarded = 0
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX"); format.calendar = calendar; format.timeZone = calendar.timeZone
        format.dateFormat = "yyyy-MM-dd HH:mm"; format.isLenient = false

        for block in blocks where block.type == "tool_use" {
            let input = block["input"]
            func item(_ key: String, _ kinds: Set<ContextPack.Kind>) -> ContextPack.Item? {
                guard let alias = input?[key]?.string else { return nil }
                return pack.items.first { $0.alias == alias && kinds.contains($0.kind) }
            }
            func text(_ key: String, limit: Int) -> String? {
                guard let t = input?[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, t.count <= limit, !Privacy.hasAddresses(t) else { return nil }
                return t
            }
            var proposal: Proposal?
            var key = ""
            switch block["name"]?.string {
            case "proponer_respuesta":
                if let m = item("correo", [.mail]), let t = text("texto", limit: 2000) {
                    proposal = .draftReply(mailID: m.ref, text: t); key = "r" + m.alias
                }
            case "proponer_invitacion":
                if let e = item("evento", [.event]), e.isInvitation, let answer = input?["respuesta"]?.string, ["aceptar", "rechazar"].contains(answer) {
                    proposal = .respondInvitation(eventID: e.ref, accept: answer == "aceptar"); key = "i" + e.alias
                }
            case "proponer_hecho":
                if let t = item("cosa", [.task, .course]), !t.fields.values.contains(ContextBuilder.unlisted) {
                    proposal = .markDone(t.kind, id: t.ref); key = "h" + t.alias
                }
            case "proponer_bloque":
                guard let target = item("para", [.task, .course, .event]), let title = text("titulo", limit: 100),
                      let start = input?["inicio"]?.string.flatMap(format.date(from:)), let end = input?["fin"]?.string.flatMap(format.date(from:)),
                      start >= now, Self.lengths.contains(end.timeIntervalSince(start)),
                      target.deadline.map({ end <= $0 }) ?? true,
                      pack.gaps.contains(where: { $0.start <= start && end <= $0.end }),
                      !taken.contains(where: { $0.start < end && start < $0.end }) else { break }
                taken.append(DateInterval(start: start, end: end))
                proposal = .calendarBlock(title: title, start: start, end: end, forID: target.ref)
                key = "b\(start.timeIntervalSince1970)"
            default: break
            }
            if let proposal, seen.insert(key).inserted {
                proposals.append(proposal)
                if let id = block["id"]?.string { accepted.insert(id) }
            } else { discarded += 1 }
        }
        return (proposals, discarded, accepted)
    }
}

extension Proposal {
    /// Vuelve a comprobar una propuesta con lo leído ahora. La app la llama al aceptarla: desde que se enseñó, el rato puede
    /// haberse ocupado, el plazo haber pasado o la tarea estar entregada. `taken` son los ratos ya aceptados que todavía
    /// no aparecen en el calendario.
    public func holds(in s: Snapshot, courses: [Course], taken: [DateInterval] = [], now: Date, calendar: Calendar) -> Bool {
        func task(_ id: String) -> Assignment? { s.assignments.first { $0.id == id && $0.state == .pending } }
        func course(_ id: String) -> Course? { courses.first { $0.id.uuidString == id && $0.doneLessons < $0.totalLessons } }
        switch self {
        case .draftReply(let id, _):
            return s.mails.contains { $0.id == id }
        case .respondInvitation(let id, _):
            return s.events.contains { $0.id == id && $0.response == .needsAction && $0.end > now }
        case .markDone(let kind, let id):
            return kind == .task ? task(id) != nil : course(id) != nil
        case .calendarBlock(_, let start, let end, let id):
            let deadline: Date?
            if let t = task(id) { deadline = t.due }
            else if let e = s.events.first(where: { $0.id == id }) { deadline = e.start }
            // Para reservar un rato vale también un curso sin las lecciones apuntadas.
            else if course(id) != nil || courses.contains(where: { $0.id.uuidString == id && $0.totalLessons == 0 }) { deadline = nil }
            else { return false }
            guard start >= now, Tools.lengths.contains(end.timeIntervalSince(start)), deadline.map({ end <= $0 }) ?? true,
                  !taken.contains(where: { $0.start < end && start < $0.end }) else { return false }
            // Los huecos del día entero: que quede poco para que empiece no lo invalida.
            return ContextBuilder.gaps(s, from: calendar.startOfDay(for: start), calendar: calendar).contains { $0.start <= start && end <= $0.end }
        }
    }
}
