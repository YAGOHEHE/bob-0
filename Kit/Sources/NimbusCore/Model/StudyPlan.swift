import Foundation

/// Un paso de un plan de estudio: un día, o un bloque de varias semanas.
public struct StudyStep: Codable, Sendable, Hashable {
    /// «Fase 1: base para orientarse».
    public var phase: String
    /// «Semana 1: Escalas, coordenadas y montaje del cuaderno».
    public var section: String
    public var title: String
    public var practice: String
    /// Cuántas sesiones ocupa. Una como poco.
    public var sessions: Int
    /// El día que le tocaba en el calendario original, «2026-11-25». Un día suelto, sin hora ni zona.
    public var planned: String?
    /// Lo que queda hecho al acabarlo.
    public var deliverable: String?

    public init(phase: String = "", section: String = "", title: String, practice: String = "", sessions: Int = 1, planned: String? = nil, deliverable: String? = nil) {
        self.phase = phase; self.section = section; self.title = title; self.practice = practice
        self.sessions = min(999, max(1, sessions)); self.planned = planned; self.deliverable = deliverable
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(phase: (try? c.decodeIfPresent(String.self, forKey: .phase)) ?? "", section: (try? c.decodeIfPresent(String.self, forKey: .section)) ?? "",
                  title: try c.decode(String.self, forKey: .title), practice: (try? c.decodeIfPresent(String.self, forKey: .practice)) ?? "",
                  sessions: (try? c.decodeIfPresent(Int.self, forKey: .sessions)) ?? 1,
                  planned: (try? c.decodeIfPresent(String.self, forKey: .planned)) ?? nil, deliverable: (try? c.decodeIfPresent(String.self, forKey: .deliverable)) ?? nil)
    }
}

extension AppSettings {
    /// El plan que ya incluye este curso y sigue vivo. Un `partOf` a sí mismo, en círculo o a un curso sin pasos no cuenta.
    public func coveringPlan(of c: Course) -> Course? {
        func parent(_ c: Course) -> Course? {
            guard let id = c.partOf, id != c.id else { return nil }
            return courses.first { $0.id == id && $0.isPlan }
        }
        guard let plan = parent(c), !plan.isPaused, plan.doneLessons < plan.totalLessons else { return nil }
        var seen: Set<UUID> = [plan.id], up = plan
        while let next = parent(up) {
            if next.id == c.id { return nil }
            guard seen.insert(next.id).inserted else { break }
            up = next
        }
        return plan
    }

    /// Se puede proponer por su cuenta: ni en pausa, ni terminado, ni dentro de un plan vivo.
    public func isProposable(_ c: Course) -> Bool {
        !c.isPaused && c.doneLessons < c.totalLessons && coveringPlan(of: c) == nil
    }
}
