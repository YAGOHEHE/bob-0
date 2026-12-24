import Foundation
import NimbusCore

/// Al conectar solo se pide lectura (`reading`). `gmailCompose` se pide aparte, la primera vez que se quiere enviar.
public enum GoogleScope: String, CaseIterable, Sendable, Codable {
    case calendarEvents = "https://www.googleapis.com/auth/calendar.events.readonly"
    case calendarList = "https://www.googleapis.com/auth/calendar.calendarlist.readonly"
    case classroomCourses = "https://www.googleapis.com/auth/classroom.courses.readonly"
    case classroomWork = "https://www.googleapis.com/auth/classroom.coursework.me.readonly"
    case gmail = "https://www.googleapis.com/auth/gmail.readonly"
    /// Crear borradores y enviarlos.
    case gmailCompose = "https://www.googleapis.com/auth/gmail.compose"

    /// Google puede nombrar un permiso concedido de otra manera que como se pidió: el de tus tareas de clase tiene dos nombres.
    init?(granted name: String) {
        switch name {
        case "https://www.googleapis.com/auth/classroom.student-submissions.me.readonly": self = .classroomWork
        default: self.init(rawValue: name)
        }
    }

    /// Lo que se pide al conectar.
    public static let reading: [GoogleScope] = allCases.filter { $0 != .gmailCompose }
}

public enum GoogleError: Error, Sendable, Equatable {
    case notConnected, needsReconnect, missingPermission, offline, cancelled
    case rateLimited(retryAfter: TimeInterval?)
    /// `apiDisabled`: falta activar esa API en el proyecto de Google.
    case apiDisabled(Source)
    case server(status: Int), badResponse
}

public protocol TokenProviding: Sendable {
    /// Token vigente; lo renueva si hace falta. Nunca se escribe en registros.
    func accessToken() async throws -> String
    /// Google deja desmarcar permisos uno a uno: hay que mirar los concedidos, no los pedidos.
    func grantedScopes() async -> Set<GoogleScope>
    /// Un 401 con un token que creíamos bueno: se descarta y se renueva una vez.
    func invalidate(_ token: String) async
}

public protocol GoogleReading: Sendable {
    /// Lee las tres fuentes por separado: si una falla, las otras siguen, y la que falla conserva lo anterior.
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot
    /// Suelta lo que guarde en memoria de lecturas anteriores.
    func forgetCache() async
}

public extension GoogleReading {
    func forgetCache() async {}
}
