import Foundation

/// Aviso que sale de la muesca con los ojos a la izquierda.
public struct Notice: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable { case greeting, leaveSoon, dueSoon, mail, course, problem }
    public enum Face: String, Codable, Sendable { case look, happy, hurry, down }
    public enum Action: Codable, Sendable, Hashable { case openWindow, openURL(URL), openSettings }
    /// Estable: el mismo hecho da siempre el mismo id, para no repetirlo.
    public var id: String
    public var kind: Kind
    public var face: Face
    public var title: String
    public var detail: String
    /// Texto corto arriba a la derecha: la hora, "Hoy", "Correo".
    public var side: String
    public var actionTitle: String?
    public var action: Action?
    /// Pasada esta hora ya no tiene sentido enseñarlo.
    public var expires: Date
    public init(id: String, kind: Kind, face: Face, title: String, detail: String, side: String = "", actionTitle: String? = nil, action: Action? = nil, expires: Date) {
        self.id = id; self.kind = kind; self.face = face; self.title = title; self.detail = detail; self.side = side; self.actionTitle = actionTitle; self.action = action; self.expires = expires
    }
}

public enum Greeting: Sendable, Equatable { case longTime, newDay(hour: Int), sameDay }

/// Decide si toca avisar y de qué. Como mucho devuelve uno: los avisos no se amontonan.
public protocol NoticeDeciding: Sendable {
    func next(plan: DayPlan, snapshot: Snapshot, settings: AppSettings, shown: Set<String>, lastShown: Date?, now: Date, calendar: Calendar) -> Notice?
    func greeting(_ g: Greeting, plan: DayPlan, settings: AppSettings, now: Date, calendar: Calendar) -> Notice
}
