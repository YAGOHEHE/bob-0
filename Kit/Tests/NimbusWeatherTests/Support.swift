import Foundation
import NimbusCore
@testable import NimbusWeather

struct Reply {
    var status = 200
    var headers: [String: String] = [:]
    var body = Data()
    var error: URLError.Code?

    static func fixture(_ name: String) -> Reply {
        Reply(body: try! Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!))
    }
    static func text(_ s: String) -> Reply { Reply(body: Data(s.utf8)) }
}

/// Sesión falsa. Cada prueba la suya, reconocida por una cabecera, para que puedan correr a la vez.
final class FakeServer: @unchecked Sendable {
    private let lock = NSLock()
    private let id = UUID().uuidString
    private var log: [URLRequest] = []
    private var next: Reply

    nonisolated(unsafe) private static var servers: [String: FakeServer] = [:]
    private static let serversLock = NSLock()

    init(_ reply: Reply) {
        next = reply
        Self.serversLock.withLock { Self.servers[id] = self }
    }
    var requests: [URLRequest] { lock.withLock { log } }
    func answer(_ reply: Reply) { lock.withLock { next = reply } }
    fileprivate func reply(to r: URLRequest) -> Reply { lock.withLock { log.append(r); return next } }
    fileprivate static func find(_ r: URLRequest) -> FakeServer? {
        let id = r.value(forHTTPHeaderField: "X-Test") ?? ""
        return serversLock.withLock { servers[id] }
    }

    var reader: WeatherReader {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeProtocol.self]
        configuration.httpAdditionalHeaders = ["X-Test": id]
        return WeatherReader(session: URLSession(configuration: configuration))
    }
}

final class FakeProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        // Sin servidor conocido se falla: ninguna prueba puede salir a la red.
        let reply = FakeServer.find(request)?.reply(to: request) ?? Reply(error: .unsupportedURL)
        if let code = reply.error { client?.urlProtocol(self, didFailWithError: URLError(code)); return }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

let madrid = WeatherPlace(name: "Madrid", region: "Comunidad de Madrid", country: "España", latitude: 40.4165, longitude: -3.70256, timeZone: "Europe/Madrid")

let madridCalendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return c
}()

func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0, year: Int = 2026) -> Date {
    madridCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}
