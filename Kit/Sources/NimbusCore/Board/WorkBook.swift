import Foundation

/// Lo que la persona decide dentro de la app. No sale de este Mac: ni a Google, ni a la IA, ni a los widgets.
public struct WorkBook: Codable, Sendable, Hashable {
    /// Tarea marcada como hecha aquí, y cuándo. No la entrega: eso solo se hace en Classroom.
    public var done: [String: Date] = [:]
    /// Minutos que la persona calcula para una tarea. Google no da este dato.
    public var minutes: [String: Int] = [:]
    /// Segundos que quedaban al dejar una tarea a medias.
    public var left: [String: Int] = [:]
    /// Lo que quedaba al contar una sesión desde un widget, por el id de la pulsación, para su «Deshacer».
    public var pressLeft: [String: Int] = [:]
    public var session: WorkSession?
    /// Ratos reservados aquí. No se escriben en Google Calendar.
    public var reserved: [WorkBlock] = []
    /// Lo aplazado con «Luego», por el id de lo que espera, y hasta cuándo.
    public var snoozed: [String: Date] = [:]
    /// Lo que ya se ha resuelto fuera («Ya está»), y cuándo.
    public var handled: [String: Date] = [:]
    /// Respuestas que han salido por aquí, por el id del correo: Gmail tarda en decir que el hilo ya está contestado.
    public var answered: [String: Date] = [:]
    /// Borradores sin enviar, por el id del correo.
    public var drafts: [String: String] = [:]
    /// Lo entregado a Gmail sin saber si ha salido, por el id del correo. Mientras esté aquí no se envía otra vez.
    public var attempts: [String: SendAttempt] = [:]
    public init() {}

    // Un campo nuevo no puede romper lo guardado.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Ni una entrada estropeada, llevarse los borradores o lo que no se sabe si ha salido.
        func all<T: Decodable>(_ key: CodingKeys) -> [String: T] { ((try? c.decodeIfPresent([String: Loose<T>].self, forKey: key)) ?? [:]).compactMapValues(\.value) }
        done = all(.done)
        minutes = all(.minutes)
        left = all(.left)
        pressLeft = all(.pressLeft)
        session = try? c.decodeIfPresent(WorkSession.self, forKey: .session)
        reserved = ((try? c.decodeIfPresent([Loose<WorkBlock>].self, forKey: .reserved)) ?? []).compactMap(\.value)
        snoozed = all(.snoozed)
        handled = all(.handled)
        answered = all(.answered)
        drafts = all(.drafts)
        attempts = all(.attempts)
    }
}

public struct SendAttempt: Codable, Sendable, Hashable {
    public var threadID: String
    public var at: Date
    public init(threadID: String, at: Date) { self.threadID = threadID; self.at = at }
}

/// Una tarea en marcha. Se guarda la hora de inicio y no los segundos: así sobrevive a cerrar la app o dormir el Mac.
public struct WorkSession: Codable, Sendable, Hashable {
    /// `TaskCard.id`: el de la tarea de Classroom, o `course:<uuid>` si es una lección.
    public var taskID: String
    public var startedAt: Date
    /// Lo que quedaba al empezar.
    public var seconds: Int
    public init(taskID: String, startedAt: Date, seconds: Int) { self.taskID = taskID; self.startedAt = startedAt; self.seconds = seconds }
    public func secondsLeft(now: Date) -> Int { max(0, seconds - max(0, Int(now.timeIntervalSince(startedAt)))) }
}

/// Un rato para una tarea: reservado, o solo propuesto.
public struct WorkBlock: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var taskID: String
    public var title: String
    public var start: Date
    public var end: Date
    public init(id: String, taskID: String, title: String, start: Date, end: Date) { self.id = id; self.taskID = taskID; self.title = title; self.start = start; self.end = end }
}

public struct WeekPlan: Sendable, Hashable {
    public var blocks: [WorkBlock]
    /// Títulos de lo que no cabe antes de su plazo.
    public var unplaced: [String]
    public init(blocks: [WorkBlock] = [], unplaced: [String] = []) { self.blocks = blocks; self.unplaced = unplaced }
}
