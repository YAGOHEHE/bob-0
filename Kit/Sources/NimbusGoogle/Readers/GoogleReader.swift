import Foundation
import NimbusCore

/// Lee Calendar, Classroom y Gmail. Solo hace peticiones GET.
public struct GoogleReader: GoogleReading {
    private let http: GoogleHTTP
    private let mailCache = MailCache()

    /// - Parameters:
    ///   - session: sin caché en disco por defecto, para no dejar asuntos ni títulos fuera de `Storing`.
    ///   - sleep: espera entre reintentos; se inyecta en las pruebas.
    public init(tokens: any TokenProviding,
                session: URLSession = GoogleReader.privateSession(),
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        http = GoogleHTTP(tokens: tokens, session: session, sleep: sleep)
    }

    public static func privateSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    public func forgetCache() async { mailCache.clear() }

    public func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        // Los datos de ejemplo nunca se mezclan con los de la cuenta.
        let old = previous?.isSample == true ? nil : previous
        // Sin nada anterior puede ser otra cuenta, o se acaban de borrar los datos.
        if old == nil { mailCache.clear() }
        async let events = readCalendar(old: old, now: now, calendar: calendar)
        async let work = readClassroom(old: old, now: now)
        async let mail = readGmail(old: old, now: now)
        let (e, a, m) = await (events, work, mail)
        return Snapshot(generatedAt: now, events: e.items, assignments: a.items, mails: m.items,
                        statuses: [.calendar: e.status, .classroom: a.status, .gmail: m.status])
    }

    private func readCalendar(old: Snapshot?, now: Date, calendar: Calendar) async -> SourceResult<DayEvent> {
        await read(.calendar, previous: old?.events ?? [], old: old, now: now) {
            try await CalendarReader(http: http).read(previous: old?.events ?? [], now: now, calendar: calendar)
        }
    }

    private func readClassroom(old: Snapshot?, now: Date) async -> SourceResult<Assignment> {
        await read(.classroom, previous: old?.assignments ?? [], old: old, now: now) {
            try await ClassroomReader(http: http).read(previous: old?.assignments ?? [])
        }
    }

    private func readGmail(old: Snapshot?, now: Date) async -> SourceResult<MailItem> {
        await read(.gmail, previous: old?.mails ?? [], old: old, now: now) {
            Reading(items: try await GmailReader(http: http, cache: mailCache).read())
        }
    }

    private func read<Item: Sendable>(_ source: Source, previous: [Item], old: Snapshot?, now: Date,
                                      body: () async throws -> Reading<Item>) async -> SourceResult<Item> {
        let lastSuccess = old?.statuses[source]?.lastSuccess
        do {
            // Si falta un permiso lo dice Google al pedir los datos. Decidirlo aquí por la lista de concedidos dejaba Classroom
            // sin leer con el permiso dado, porque en esa lista puede venir con otro nombre.
            let reading = try await body()
            if let problem = reading.problem {
                let status = reading.isPartial ? SourceStatus(state: .partial(problem), lastSuccess: now)
                    : SourceStatus(state: .failed(problem), lastSuccess: lastSuccess)
                return SourceResult(items: reading.items, status: status)
            }
            return SourceResult(items: reading.items, status: SourceStatus(state: .ok, lastSuccess: now))
        } catch {
            let state = Self.state(for: error, source: source) ?? old?.statuses[source]?.state ?? .notConnected
            return SourceResult(items: previous, status: SourceStatus(state: state, lastSuccess: lastSuccess))
        }
    }

    /// Así empieza el motivo cuando falta activar una API: la interfaz junta esos avisos en uno.
    public static let apiDisabledPrefix = "Falta activar"

    /// Nil cuando la lectura se canceló: no dice nada nuevo sobre la fuente.
    static func state(for error: any Error, source: Source) -> SourceStatus.State? {
        if error is CancellationError { return nil }
        if error is KeychainError { return .failed("No he podido usar el llavero.") }
        if let url = error as? URLError { return url.code == .cancelled ? nil : .offline }
        let name = switch source {
        case .calendar: "Calendar"
        case .classroom: "Classroom"
        case .gmail: "Gmail"
        case .coursera: "Coursera"
        }
        switch error as? GoogleError {
        case .notConnected: return .notConnected
        case .needsReconnect: return .needsReconnect
        case .missingPermission: return .missingPermission
        case .offline: return .offline
        case .cancelled: return nil
        case .rateLimited: return .failed("Google pide esperar antes de volver a leer \(name).")
        case .apiDisabled: return .failed("\(GoogleReader.apiDisabledPrefix) \(name) en tu proyecto de Google.")
        case .server(status: 403): return .failed("Google no deja leer \(name) con esta cuenta.")
        case .server(let status): return .failed("Google ha fallado al leer \(name) (error \(status)).")
        case .badResponse, nil: return .failed("No he entendido la respuesta de \(name).")
        }
    }
}

/// Lo leído de una fuente. `problem` avisa de que falta una parte, que se ha rellenado con lo anterior.
struct Reading<Item: Sendable>: Sendable {
    var items: [Item]
    var problem: String? = nil
    /// Falso si, aun con elementos, la fuente no se puede dar por leída.
    var isPartial = true
}

private struct SourceResult<Item: Sendable>: Sendable {
    var items: [Item]
    var status: SourceStatus
}

/// Fallo de un solo calendario o curso.
enum PartFailure {
    /// Ya no existe: se quita.
    case gone
    /// Falla solo esa parte: se conserva lo suyo y se avisa.
    case broken

    /// Los demás errores afectan a toda la fuente y se relanzan.
    init(_ error: any Error) throws {
        switch error as? GoogleError {
        case .server(status: 404), .server(status: 410): self = .gone
        case .server, .badResponse: self = .broken
        default: throw error
        }
    }
}
