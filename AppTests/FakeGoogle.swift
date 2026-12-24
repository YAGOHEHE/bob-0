import Foundation
import NimbusCore
@testable import NimbusGoogle
import NimbusWeather
import Testing

/// Un servidor de mentira que contesta como Google y Open-Meteo. Nada sale a la red: lo que no conoce, falla.
final class FakeGoogle: TokenProviding, AuthControlling, @unchecked Sendable {
    typealias JSON = [String: Any]

    struct Reply { var status = 200; var json: JSON = [:]; var error: URLError.Code? }

    private let lock = NSLock()
    private let id = UUID().uuidString
    private var replies: [(fragment: String, reply: Reply)] = []
    private var log: [URL] = []

    var calendars: [JSON] = [["id": "yo@example.com", "summary": "yo@example.com", "selected": true, "primary": true]]
    /// Por el id del calendario.
    var events: [String: [JSON]] = [:]
    var courses: [JSON] = []
    var work: [String: [JSON]] = [:]
    var submissions: [String: [JSON]] = [:]
    /// Los hilos de la bandeja, el más reciente primero.
    var threads: [JSON] = []
    var weather: JSON = [:]
    var scopes = Set(GoogleScope.allCases)
    var delay: TimeInterval = 0

    // La cuenta.
    var account: GoogleAuth.State = .connected
    var hasClientFile = true

    nonisolated(unsafe) private static var servers: [String: FakeGoogle] = [:]
    private static let serversLock = NSLock()

    init() { Self.serversLock.withLock { Self.servers[id] = self } }

    func accessToken() async throws -> String { id }
    func grantedScopes() async -> Set<GoogleScope> { scopes }
    func invalidate(_ token: String) async {}
    func importClientFile(_ url: URL) throws { hasClientFile = true }
    func state() async throws -> GoogleAuth.State { account }
    func connect() async throws -> Set<GoogleScope> { account = .connected; return scopes }
    func disconnect() async throws -> Bool { account = .notConnected; return true }
    func accountAddress() async -> String? { "yo@example.com" }

    /// Lo que contesten las direcciones que lleven `fragment`. Nil lo quita.
    func on(_ fragment: String, _ reply: Reply?) {
        lock.withLock {
            replies.removeAll { $0.fragment == fragment }
            if let reply { replies.append((fragment, reply)) }
        }
    }
    var requests: [URL] { lock.withLock { log } }
    static func disabled(_ api: String) -> Reply {
        Reply(status: 403, json: ["error": ["code": 403, "message": "\(api) has not been used in project 1 before or it is disabled.",
                                            "status": "PERMISSION_DENIED", "details": [["reason": "SERVICE_DISABLED"]]]])
    }

    /// El tiempo no lleva token: se reconoce por la cabecera que pone la sesión.
    static let header = "X-Fake-Server"
    private var configuration: URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [FakeGoogleProtocol.self]
        c.httpAdditionalHeaders = [Self.header: id]
        return c
    }
    var reader: GoogleReader { GoogleReader(tokens: self, session: URLSession(configuration: configuration)) { _ in } }
    var weatherReader: WeatherReader { WeatherReader(session: URLSession(configuration: configuration)) }

    static func server(for request: URLRequest) -> FakeGoogle? {
        let token = request.value(forHTTPHeaderField: "Authorization")?.dropFirst("Bearer ".count).description
        let id = token ?? request.value(forHTTPHeaderField: header) ?? ""
        return serversLock.withLock { servers[id] }
    }

    func reply(to url: URL) -> Reply {
        lock.withLock {
            log.append(url)
            if let found = replies.last(where: { url.absoluteString.contains($0.fragment) }) { return found.reply }
            let c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            func query(_ name: String) -> String? { c.queryItems?.first { $0.name == name }?.value }
            let parts = c.path.split(separator: "/").map(String.init)
            /// Una página de `size`, con su `nextPageToken`.
            func page(_ key: String, _ all: [JSON], _ size: Int) -> Reply {
                let from = query("pageToken").flatMap(Int.init) ?? 0
                var body: JSON = [:]
                if from < all.count { body[key] = Array(all[from..<min(all.count, from + size)]) }
                if from + size < all.count { body["nextPageToken"] = String(from + size) }
                return Reply(json: body)
            }
            if url.host == "api.open-meteo.com" { return Reply(json: weather) }
            // Lo que no se ha concedido lo niega Google.
            let needed: [GoogleScope] = switch url.host {
            case "classroom.googleapis.com": [url.path.contains("courseWork") ? .classroomWork : .classroomCourses]
            case "gmail.googleapis.com": [.gmail]
            case "www.googleapis.com": [url.path.hasSuffix("calendarList") ? .calendarList : .calendarEvents]
            default: []
            }
            if !scopes.isSuperset(of: needed) {
                return Reply(status: 403, json: ["error": ["code": 403, "message": "Request had insufficient authentication scopes.", "status": "PERMISSION_DENIED",
                                                           "details": [["reason": "ACCESS_TOKEN_SCOPE_INSUFFICIENT"]]]])
            }
            switch (parts.first, parts.last) {
            case ("calendar", "calendarList"): return page("items", calendars, 250)
            case ("calendar", "events"):
                let format = ISO8601DateFormatter()
                guard let from = query("timeMin").flatMap(format.date), let to = query("timeMax").flatMap(format.date) else { return Reply(status: 400) }
                // Google no manda lo que acaba antes de `timeMin` ni lo que empieza después de `timeMax`.
                let all = (events[parts[3]] ?? []).filter { e in
                    func moment(_ key: String) -> Date? {
                        let t = e[key] as? JSON
                        return (t?["dateTime"] as? String).flatMap(format.date) ?? (t?["date"] as? String).flatMap { format.date(from: $0 + "T00:00:00Z") }
                    }
                    guard let start = moment("start"), let end = moment("end") else { return true }
                    return end > from && start < to
                }
                return page("items", all, 25)
            case ("v1", "courses"): return page("courses", courses, 100)
            case ("v1", "courseWork"): return page("courseWork", work[parts[2]] ?? [], 20)
            case ("v1", "studentSubmissions"): return page("studentSubmissions", submissions[parts[2]] ?? [], 20)
            case ("gmail", "profile"): return Reply(json: ["emailAddress": "yo@example.com"])
            case ("gmail", "threads"):
                let q = query("q") ?? ""
                let hidden = ["promotions", "social", "forums"].filter { q.contains("-category:\($0)") }.map { "CATEGORY_\($0.uppercased())" }
                let list = threads.filter { t in
                    let labels = (t["messages"] as? [JSON] ?? []).flatMap { $0["labelIds"] as? [String] ?? [] }
                    let senders = (t["messages"] as? [JSON] ?? []).flatMap { ($0["payload"] as? JSON)?["headers"] as? [[String: String]] ?? [] }.filter { $0["name"] == "From" }.compactMap { $0["value"] }
                    if q.contains("-from:classroom.google.com"), !senders.isEmpty, senders.allSatisfy({ $0.contains("@classroom.google.com") }) { return false }
                    return Set(labels).isDisjoint(with: hidden)
                }
                return page("threads", list.map { ["id": $0["id"]!, "historyId": "1"] }, query("maxResults").flatMap(Int.init) ?? 100)
            default:
                if parts.count > 1, parts[parts.count - 2] == "threads", let t = threads.first(where: { $0["id"] as? String == parts.last }) { return Reply(json: t) }
                return Reply(status: 404)
            }
        }
    }

    // MARK: Piezas

    static func stamp(_ date: Date, _ zone: String = "Europe/Madrid") -> String {
        ISO8601DateFormatter.string(from: date, timeZone: TimeZone(identifier: zone)!, formatOptions: .withInternetDateTime)
    }
    static func event(_ id: String, _ title: String?, _ start: Date, _ end: Date, zone: String = "Europe/Madrid", series: String? = nil, answer: String? = nil,
                      _ extra: JSON = [:]) -> JSON {
        var e: JSON = ["id": id, "iCalUID": "\(series ?? id)@google.com", "status": "confirmed", "htmlLink": "https://www.google.com/calendar/event?eid=\(id)",
                       "start": ["dateTime": stamp(start, zone), "timeZone": zone], "end": ["dateTime": stamp(end, zone), "timeZone": zone]]
        if let title { e["summary"] = title }
        if let series { e["recurringEventId"] = series }
        if let answer { e["attendees"] = [["email": "otra@example.com", "responseStatus": "accepted"], ["email": "yo@example.com", "self": true, "responseStatus": answer]] }
        return e.merging(extra) { $1 }
    }
    static func allDay(_ id: String, _ title: String, _ from: String, _ to: String, _ extra: JSON = [:]) -> JSON {
        (["id": id, "iCalUID": "\(id)@google.com", "status": "confirmed", "summary": title, "start": ["date": from], "end": ["date": to]] as JSON).merging(extra) { $1 }
    }
    static func work(_ id: String, _ title: String?, due: Date?, noTime: Bool = false) -> JSON {
        var w: JSON = ["id": id, "state": "PUBLISHED", "alternateLink": "https://classroom.google.com/c/x/a/\(id)/details"]
        if let title { w["title"] = title }
        if let due {
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC")!
            let c = utc.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            w["dueDate"] = ["year": c.year!, "month": c.month!, "day": c.day!]
            // Google omite lo que vale cero.
            if !noTime { w["dueTime"] = ["hours": c.hour!, "minutes": c.minute!].filter { $0.value != 0 } }
        }
        return w
    }
    static func message(_ id: String, from: String?, subject: String?, snippet: String = "", at: Date, to: String = "yo@example.com",
                        labels: [String] = ["INBOX", "UNREAD", "CATEGORY_PERSONAL"], headers: [String: String] = [:]) -> JSON {
        var list: [[String: String]] = [["name": "To", "value": to]]
        if let from { list.append(["name": "From", "value": from]) }
        if let subject { list.append(["name": "Subject", "value": subject]) }
        list += headers.map { ["name": $0.key, "value": $0.value] }
        return ["id": id, "labelIds": labels, "internalDate": String(Int(at.timeIntervalSince1970 * 1000)), "snippet": snippet, "payload": ["headers": list]]
    }
    static func thread(_ id: String, _ messages: [JSON]) -> JSON { ["id": id, "messages": messages] }

    /// Una semana de Open-Meteo desde el día de `now`. `rain`: a qué horas de cada día llueve.
    static func forecast(now: Date, zone: String = "Europe/Madrid", rain: ClosedRange<Int>? = nil) -> JSON {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: zone)!
        let start = cal.startOfDay(for: now), offset = cal.timeZone.secondsFromGMT(for: now)
        let hours = (0..<168).map { start.addingTimeInterval(Double($0) * 3600) }
        func wet(_ d: Date) -> Bool { rain?.contains(cal.component(.hour, from: d)) == true }
        let days = (0..<7).map { cal.date(byAdding: .day, value: $0, to: start)! }
        return ["utc_offset_seconds": offset,
                "hourly": ["time": hours.map { Int($0.timeIntervalSince1970) }, "temperature_2m": hours.map { _ in 9.4 }, "weather_code": hours.map { wet($0) ? 61 : 3 },
                           "precipitation_probability": hours.map { wet($0) ? 90 : 5 }, "precipitation": hours.map { wet($0) ? 1.2 : 0 }, "is_day": hours.map { _ in 1 }],
                "daily": ["time": days.map { Int($0.timeIntervalSince1970) }, "temperature_2m_max": days.map { _ in 11.0 }, "temperature_2m_min": days.map { _ in 3.0 },
                          "weather_code": days.map { _ in 61 }, "sunrise": days.map { Int($0.timeIntervalSince1970) + 8 * 3600 + 34 * 60 },
                          "sunset": days.map { Int($0.timeIntervalSince1970) + 17 * 3600 + 54 * 60 }]]
    }
}

final class FakeGoogleProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let server = FakeGoogle.server(for: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        if server.delay > 0 { Thread.sleep(forTimeInterval: server.delay) }
        let reply = server.reply(to: request.url!)
        if let code = reply.error { client?.urlProtocol(self, didFailWithError: URLError(code)); return }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: reply.json))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
