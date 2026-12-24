import Foundation
import Network
import NimbusCore
import Testing
@testable import NimbusAI

/// Servidor HTTP de mentira en 127.0.0.1. Nada de estas pruebas sale del Mac.
final class FakeServer: @unchecked Sendable {
    struct Request: Sendable {
        var method: String, path: String
        var headers: [String: String]
        var body: Data
        var json: JSONValue { (try? JSONDecoder().decode(JSONValue.self, from: body)) ?? .null }
        var text: String { String(decoding: body, as: UTF8.self) }
    }
    struct Reply: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var chunks: [Data] = []
        /// Deja la conexión abierta después de los trozos.
        var hang = false
        /// Corta una respuesta «chunked» sin terminarla.
        var abort = false
    }

    private let listener: NWListener
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "fake-server")
    private var log: [Request] = []
    private var replies: [Reply]
    private var closed = 0
    let url: URL

    var requests: [Request] { lock.withLock { log } }
    var closedByClient: Int { lock.withLock { closed } }

    /// Se sirven en orden; la última se repite.
    init(_ replies: Reply...) {
        self.replies = replies
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try! NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        let box = Box()
        listener.newConnectionHandler = { box.accept?($0) }
        listener.start(queue: queue)
        ready.wait()
        url = URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")!
        box.accept = { [weak self] c in self?.serve(c) }
    }
    deinit { listener.cancel() }

    private final class Box: @unchecked Sendable { var accept: ((NWConnection) -> Void)? }

    func set(_ new: Reply...) { set(all: new) }
    func set(all new: [Reply]) { lock.withLock { replies = new } }

    private func serve(_ c: NWConnection) {
        c.start(queue: queue)
        read(c, Data())
    }

    private func read(_ c: NWConnection, _ buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            guard let self else { return }
            let all = buffer + (data ?? Data())
            if let request = Self.parse(all) {
                let reply = self.lock.withLock { () -> Reply in
                    self.log.append(request)
                    return self.replies.count > 1 ? self.replies.removeFirst() : self.replies[0]
                }
                watch(c)
                send(c, reply)
            } else if !done && error == nil {
                read(c, all)
            }
        }
    }

    private func watch(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, done, error in
            if done || error != nil { self?.lock.withLock { self?.closed += 1 } }
        }
    }

    private static func parse(_ data: Data) -> Request? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let body = data[end.upperBound...]
        guard body.count >= Int(headers["content-length"] ?? "0") ?? 0 else { return nil }
        let first = lines[0].split(separator: " ")
        return Request(method: String(first[0]), path: String(first[1]), headers: headers, body: Data(body))
    }

    private func send(_ c: NWConnection, _ reply: Reply) {
        var head = "HTTP/1.1 \(reply.status) X\r\nConnection: close\r\n"
        if reply.abort { head += "Transfer-Encoding: chunked\r\n" }
        if reply.headers["Content-Type"] == nil { head += "Content-Type: text/event-stream\r\n" }
        for (k, v) in reply.headers { head += "\(k): \(v)\r\n" }
        var pieces = [Data((head + "\r\n").utf8)]
        pieces += reply.abort ? reply.chunks.map { Data("\(String($0.count, radix: 16))\r\n".utf8) + $0 + Data("\r\n".utf8) } : reply.chunks
        func next(_ i: Int) {
            guard i < pieces.count else {
                if reply.abort { queue.asyncAfter(deadline: .now() + 0.05) { c.cancel() } }
                else if !reply.hang { c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in }) }
                return
            }
            c.send(content: pieces[i], completion: .contentProcessed { [queue] _ in
                queue.asyncAfter(deadline: .now() + 0.002) { next(i + 1) }
            })
        }
        next(0)
    }
}

// MARK: El formato Messages

func obj(_ o: [String: Any]) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]), as: UTF8.self) }
func event(_ o: [String: Any]) -> String { "event: \(o["type"]!)\ndata: \(obj(o))\n\n" }

enum Block {
    case text(String), thinking(String), tool(String, [String: Any], id: String = "toolu_1"), fallback
}

func stream(_ blocks: [Block] = [.text("Vale.")], stop: String = "end_turn", model: String = "claude-sonnet-5-6",
            input: Int = 1000, output: Int = 100, iterations: [[String: Any]]? = nil, finish: Bool = true) -> String {
    var s = event(["type": "message_start", "message": ["model": model, "usage": ["input_tokens": input, "output_tokens": 1]]])
    for (i, block) in blocks.enumerated() {
        func start(_ b: [String: Any]) { s += event(["type": "content_block_start", "index": i, "content_block": b]) }
        func delta(_ d: [String: Any]) { s += event(["type": "content_block_delta", "index": i, "delta": d]) }
        switch block {
        case .text(let t): start(["type": "text", "text": ""]); delta(["type": "text_delta", "text": t])
        case .thinking(let t):
            start(["type": "thinking", "thinking": "", "signature": ""])
            delta(["type": "thinking_delta", "thinking": t]); delta(["type": "signature_delta", "signature": "firma-\(t)"])
        case .tool(let name, let args, let id):
            start(["type": "tool_use", "id": id, "name": name, "input": [:]])
            let json = obj(args), half = json.index(json.startIndex, offsetBy: json.count / 2)
            delta(["type": "input_json_delta", "partial_json": String(json[..<half])])
            delta(["type": "input_json_delta", "partial_json": String(json[half...])])
        case .fallback: start(["type": "fallback", "from": ["model": "claude-sonnet-5-6"], "to": ["model": "claude-sonnet-5"]])
        }
        s += event(["type": "content_block_stop", "index": i])
    }
    var usage: [String: Any] = ["output_tokens": output]
    if let iterations { usage["iterations"] = iterations }
    if finish {
        s += event(["type": "message_delta", "delta": ["stop_reason": stop], "usage": usage])
        s += event(["type": "message_stop"])
    }
    return s
}

func ok(_ s: String) -> FakeServer.Reply { .init(chunks: [Data(s.utf8)]) }
func ok(_ blocks: [Block], stop: String = "end_turn") -> FakeServer.Reply { ok(stream(blocks, stop: stop)) }
func fail(_ status: Int, _ type: String = "api_error", headers: [String: String] = [:], message: String = "x", details: [String: Any] = [:]) -> FakeServer.Reply {
    .init(status: status, headers: headers.merging(["Content-Type": "application/json"]) { $1 },
          chunks: [Data(obj(["type": "error", "error": ["type": type, "message": message, "details": details]]).utf8)])
}

// MARK: Datos inventados

let madrid: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return c
}()
func at(_ s: String) -> Date {
    let f = DateFormatter()
    f.calendar = madrid; f.timeZone = madrid.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.date(from: s)!
}
let now = at("2027-01-12 13:00")
let secretKey = "sk-prueba-SECRETA-0000-wxyz"

func snapshot() -> Snapshot {
    Snapshot(generatedAt: now, events: [
        DayEvent(id: "google-event-1", title: "Clase de Física", start: at("2027-01-12 16:00"), end: at("2027-01-12 17:00"), location: "Aula 12 https://zoom.example.com/j/99"),
        DayEvent(id: "google-event-2", title: "Grupo de estudio", start: at("2027-01-13 16:00"), end: at("2027-01-13 17:00"), response: .needsAction),
    ], assignments: [
        Assignment(id: "google-task-1", courseID: "c1", courseName: "Física", title: "Informe de laboratorio", due: at("2027-01-13 12:00")),
    ], mails: [
        MailItem(id: "google-mail-1", threadID: "google-thread-1", fromName: "García", fromAddress: "garcia@secreto.example",
                 subject: "Repaso del jueves", snippet: "¿Quedamos? Escribe a otra@secreto.example o entra en www.enlace.example/clave", date: at("2027-01-12 09:00"),
                 url: URL(string: "https://mail.google.com/x")),
    ], statuses: Dictionary(uniqueKeysWithValues: Source.allCases.map { ($0, SourceStatus(state: .ok, lastSuccess: now)) }))
}
let courses = [Course(name: "Álgebra lineal", totalLessons: 30, doneLessons: 4)]

final class Waits: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [TimeInterval] = []
    var list: [TimeInterval] { lock.withLock { all } }
    func add(_ t: TimeInterval) { lock.withLock { all.append(t) } }
}

/// Un asistente enchufado al servidor de mentira.
struct Bench {
    let server: FakeServer
    /// La web china de MiniMax, aparte: así se ve a cuál de las dos llega cada cosa.
    let china = FakeServer(ok(stream()))
    let keys = MemoryAIKeys()
    let store = AIStore(directory: nil)
    let waits = Waits()
    let assistant: Assistant

    init(_ replies: FakeServer.Reply..., server existing: FakeServer? = nil, base: URL? = nil) {
        let server = existing ?? FakeServer(ok(stream()))
        if !replies.isEmpty { server.set(all: replies) }
        self.server = server
        for p in AIProvider.allCases { try! keys.save(APIKey(secretKey), for: p) }
        let keys = keys, waits = waits
        let urls: [MiniMaxServer: URL] = [.international: base ?? server.url, .china: china.url]
        assistant = Assistant(store: store) { provider, web in
            AIClient(provider: provider, keys: keys, server: web, base: urls[web]!) { waits.add($0) }
        }
    }

    func ask(_ q: String = "¿Qué tengo hoy?", kind: AskKind = .everyday, _ s: Snapshot = snapshot(), at date: Date = now) async throws -> Answer {
        try await assistant.ask(q, kind: kind, snapshot: s, courses: courses, now: date, calendar: madrid)
    }

    func ask(_ s: Snapshot) async throws -> Answer { try await ask("¿Qué tengo hoy?", s) }

    func configure(_ change: (inout AIConfig) -> Void) { var c = store.config; change(&c); store.config = c }
}

/// Los textos de cada turno de la persona.
func userTexts(_ request: FakeServer.Request) -> [String] {
    (request.json["messages"]?.array ?? []).filter { $0["role"]?.string == "user" }
        .flatMap { $0["content"]?.array ?? [] }.compactMap { $0["text"]?.string }
}
