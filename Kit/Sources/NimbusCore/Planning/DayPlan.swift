import Foundation

/// La postura de los dos puntos: dice el estado sin texto.
public enum DotsPose: String, Codable, Sendable { case calm, working, needsYou, asleep, offline }

/// Algo que pide tu atención, ya ordenado por urgencia.
public struct AttentionItem: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable { case mail, assignment, event }
    public var id: String
    public var kind: Kind
    public var title: String
    public var detail: String
    public var date: Date?
    public var url: URL?
    /// Más alto, más urgente.
    public var urgency: Int
    public init(id: String, kind: Kind, title: String, detail: String, date: Date?, url: URL?, urgency: Int) {
        self.id = id; self.kind = kind; self.title = title; self.detail = detail; self.date = date; self.url = url; self.urgency = urgency
    }
}

public struct Gap: Codable, Sendable, Hashable { public var start: Date; public var end: Date
    public init(start: Date, end: Date) { self.start = start; self.end = end }
    public var minutes: Int { Int((end.timeIntervalSince(start) / 60).rounded(.down)) } }

public struct CourseSuggestion: Codable, Sendable, Hashable { public var courseID: UUID; public var gap: Gap
    public init(courseID: UUID, gap: Gap) { self.courseID = courseID; self.gap = gap } }

/// Lo que se enseña, ya decidido. La interfaz no vuelve a calcular nada.
public struct DayPlan: Codable, Sendable, Hashable {
    public var day: Date
    public var headline: String
    public var detail: String
    public var events: [DayEvent]
    public var allDay: [DayEvent]
    public var gaps: [Gap]
    public var attention: [AttentionItem]
    public var next: DayEvent?
    public var suggestion: CourseSuggestion?
    public var pose: DotsPose
    public init(day: Date, headline: String, detail: String, events: [DayEvent] = [], allDay: [DayEvent] = [], gaps: [Gap] = [], attention: [AttentionItem] = [], next: DayEvent? = nil, suggestion: CourseSuggestion? = nil, pose: DotsPose = .calm) {
        self.day = day; self.headline = headline; self.detail = detail; self.events = events; self.allDay = allDay; self.gaps = gaps; self.attention = attention; self.next = next; self.suggestion = suggestion; self.pose = pose
    }
}

/// Única entrada a las reglas del día. Función pura: mismos datos y misma hora, mismo resultado.
public protocol DayPlanning: Sendable { func plan(_ s: Snapshot, settings: AppSettings, now: Date, calendar: Calendar) -> DayPlan }
