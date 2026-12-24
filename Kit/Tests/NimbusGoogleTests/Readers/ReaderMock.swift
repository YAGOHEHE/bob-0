import Foundation
import NimbusCore
@testable import NimbusGoogle

/// Respuesta simulada. `error` imita un fallo de red.
struct ReaderReply {
    var status = 200
    var headers: [String: String] = [:]
    var body = Data()
    var error: URLError.Code?

    static func json(_ name: String, status: Int = 200, headers: [String: String] = [:]) -> ReaderReply {
        let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/lectura")!
        return ReaderReply(status: status, headers: headers, body: try! Data(contentsOf: url))
    }
    static func status(_ status: Int, headers: [String: String] = [:]) -> ReaderReply { ReaderReply(status: status, headers: headers) }
    static let offline = ReaderReply(error: .notConnectedToInternet)
}

/// Cada prueba tiene su servidor, reconocido por el prefijo del token: así pueden correr a la vez.
final class ReaderServer: TokenProviding, @unchecked Sendable {
    private let lock = NSLock()
    private let id = UUID().uuidString
    private var generation = 1
    private var log: [URLRequest] = []
    private var waits: [TimeInterval] = []
    private var overrides: [(String, [ReaderReply])] = []
    var scopes = Set(GoogleScope.allCases)
    var tokenError: GoogleError?

    nonisolated(unsafe) private static var servers: [String: ReaderServer] = [:]
    private static let serversLock = NSLock()

    init() { Self.serversLock.withLock { Self.servers[id] = self } }
    static func server(for request: URLRequest) -> ReaderServer? {
        let token = request.value(forHTTPHeaderField: "Authorization")?.dropFirst("Bearer ".count) ?? ""
        let id = String(token.prefix(36))
        return serversLock.withLock { servers[id] }
    }

    func accessToken() async throws -> String {
        if let tokenError { throw tokenError }
        return lock.withLock { "\(id)-\(generation)" }
    }
    func grantedScopes() async -> Set<GoogleScope> { scopes }
    func invalidate(_ token: String) async { lock.withLock { if token == "\(id)-\(generation)" { generation += 1 } } }

    var requests: [URLRequest] { lock.withLock { log } }
    var slept: [TimeInterval] { lock.withLock { waits } }
    var tokenGeneration: Int { lock.withLock { generation } }

    /// Sustituye las respuestas de las direcciones que contengan `fragment`. La última se repite.
    func on(_ fragment: String, _ replies: ReaderReply...) { lock.withLock { overrides.append((fragment, replies)) } }

    func reply(to request: URLRequest) -> ReaderReply {
        lock.withLock {
            log.append(request)
            let url = request.url!.absoluteString
            if let i = overrides.lastIndex(where: { url.contains($0.0) }) {
                let next = overrides[i].1[0]
                if overrides[i].1.count > 1 { overrides[i].1.removeFirst() }
                return next
            }
            return Self.needed(request.url!).map(scopes.contains) == false ? .json("error-403-scope", status: 403) : Self.normal(request.url!)
        }
    }

    /// El permiso que Google pide para esa dirección.
    private static func needed(_ url: URL) -> GoogleScope? {
        switch url.host {
        case "classroom.googleapis.com": url.path.contains("courseWork") ? .classroomWork : .classroomCourses
        case "gmail.googleapis.com": .gmail
        default: url.path.hasSuffix("calendarList") ? .calendarList : .calendarEvents
        }
    }

    private static func normal(_ url: URL) -> ReaderReply {
        let c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        let path = c.percentEncodedPath, page = c.queryItems?.first { $0.name == "pageToken" }?.value
        switch path {
        case "/calendar/v3/users/me/calendarList": return .json(page == nil ? "calendar-list-1" : "calendar-list-2")
        case "/calendar/v3/calendars/yo@example.com/events": return .json(page == nil ? "events-primary-1" : "events-primary-2")
        case "/calendar/v3/calendars/es.ejemplo%23holiday@group.v.calendar.google.com/events": return .json("events-holidays")
        case "/calendar/v3/calendars/abc123@import.calendar.google.com/events": return .json("events-coursera")
        case "/v1/courses": return .json(page == nil ? "courses-1" : "courses-2")
        case "/v1/courses/101/courseWork": return .json(page == nil ? "coursework-101" : "coursework-101-p2")
        case "/v1/courses/101/courseWork/-/studentSubmissions": return .json(page == nil ? "submissions-101" : "submissions-101-p2")
        case "/v1/courses/202/courseWork": return .json("coursework-202")
        case "/v1/courses/202/courseWork/-/studentSubmissions": return .json("submissions-202")
        case "/v1/courses/303/courseWork": return .json("empty")
        case "/gmail/v1/users/me/profile": return .json("profile")
        case "/gmail/v1/users/me/threads": return .json(page == nil ? "threads-1" : "threads-2")
        case "/gmail/v1/users/me/threads/t1": return .json("thread-t1")
        case "/gmail/v1/users/me/threads/t2": return .json("thread-t2")
        case "/gmail/v1/users/me/threads/t3": return .json("thread-t3")
        default: return .status(404)
        }
    }

    var reader: GoogleReader {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ReaderProtocol.self]
        return GoogleReader(tokens: self, session: URLSession(configuration: configuration)) { [self] seconds in
            lock.withLock { waits.append(seconds) }
        }
    }
}

final class ReaderProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        // Sin servidor conocido se falla: ninguna prueba puede salir a la red.
        let reply = ReaderServer.server(for: request)?.reply(to: request) ?? ReaderReply(error: .unsupportedURL)
        if let code = reply.error { client?.urlProtocol(self, didFailWithError: URLError(code)); return }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
