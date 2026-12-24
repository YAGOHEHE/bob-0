import Darwin
import Foundation
@testable import NimbusGoogle

/// Google de mentira: apunta lo que se le pide y contesta lo que diga la prueba. Puede quedarse parado.
actor FakeGoogle {
    private(set) var requests: [URLRequest] = []
    private var responder: @Sendable (URLRequest) throws -> (Int, String, [String: String])
    private var held = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ responder: @escaping @Sendable (URLRequest) throws -> (Int, String, [String: String]) = { _ in (200, tokenJSON(), [:]) }) {
        self.responder = responder
    }
    func answer(_ responder: @escaping @Sendable (URLRequest) throws -> (Int, String, [String: String])) { self.responder = responder }
    func hold() { held = true }
    func release() { held = false; waiting.forEach { $0.resume() }; waiting = [] }

    func handle(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if held { await withCheckedContinuation { waiting.append($0) } }
        let (status, body, headers) = try responder(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }
    nonisolated var transport: GoogleAuth.Transport { { try await self.handle($0) } }

    func waitForRequests(_ n: Int) async throws {
        for _ in 0..<500 where requests.count < n { try await Task.sleep(for: .milliseconds(10)) }
    }
}

func tokenJSON(access: String = "access-1", refresh: String? = "refresh-1", scopes: [GoogleScope]? = GoogleScope.reading) -> String {
    var fields = ["\"access_token\":\"\(access)\"", "\"expires_in\":3600", "\"token_type\":\"Bearer\""]
    if let refresh { fields.append("\"refresh_token\":\"\(refresh)\"") }
    if let scopes { fields.append("\"scope\":\"\(scopes.map(\.rawValue).joined(separator: " "))\"") }
    return "{\(fields.joined(separator: ","))}"
}

func form(_ request: URLRequest) -> [String: String] {
    var out: [String: String] = [:]
    for pair in String(decoding: request.httpBody ?? Data(), as: UTF8.self).split(separator: "&") {
        let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map { String($0).removingPercentEncoding! }
        out[parts[0]] = parts[1]
    }
    return out
}

final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_800_000_000)
    var now: Date { lock.withLock { date } }
    func advance(_ s: TimeInterval) { lock.withLock { date += s } }
}

final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T { get { lock.withLock { stored } } set { lock.withLock { stored = newValue } } }
}

/// Cliente TCP a pelo contra 127.0.0.1, para mandar la petición como queramos. Nil si no hay nadie escuchando.
func rawHTTP(port: UInt16, chunks: [String]) async -> String? {
    await withCheckedContinuation { c in
        DispatchQueue.global().async {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            defer { close(fd) }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            var limit = timeval(tv_sec: 3, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            var one: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            let connected = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
            guard connected == 0 else { c.resume(returning: nil); return }
            for chunk in chunks {
                _ = chunk.withCString { send(fd, $0, strlen($0), 0) }
                if chunks.count > 1 { usleep(40_000) }
            }
            var response = Data(), buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let n = recv(fd, &buffer, buffer.count, 0)
                if n <= 0 { break }
                response.append(contentsOf: buffer[0..<n])
            }
            c.resume(returning: String(decoding: response, as: UTF8.self))
        }
    }
}

func get(_ port: UInt16, _ path: String) async -> String? {
    await rawHTTP(port: port, chunks: ["GET \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n"])
}

struct AuthRequest {
    let url: URL
    let query: [String: String]
    init(_ url: URL) {
        self.url = url
        query = Dictionary(uniqueKeysWithValues: URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value ?? "") })
    }
    var port: UInt16 { UInt16(URL(string: query["redirect_uri"]!)!.port!) }
    var state: String { query["state"]! }
}

let testClient = ClientFile(clientID: "id-de-prueba.apps.googleusercontent.com", clientSecret: "secreto-de-prueba")

func keychainWithClient() -> MemoryKeychain {
    MemoryKeychain(["client": try! JSONEncoder().encode(testClient)])
}

func keychainConnected(refresh: String = "refresh-0") -> MemoryKeychain {
    let k = keychainWithClient()
    let scopes = GoogleScope.reading.map { "\"\($0.rawValue)\"" }.joined(separator: ",")
    try! k.write(Data("{\"clientID\":\"\(testClient.clientID)\",\"refreshToken\":\"\(refresh)\",\"scopes\":[\(scopes)]}".utf8), account: "session")
    return k
}
