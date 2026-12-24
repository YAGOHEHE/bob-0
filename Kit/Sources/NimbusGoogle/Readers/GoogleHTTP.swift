import Foundation
import NimbusCore

/// Ninguna petición a Google sigue una redirección: el token o la clave del cliente acabarían en otro sitio.
final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

extension URL {
    /// Lo leído solo puede abrir páginas web, venga lo que venga en la respuesta.
    static func web(_ text: String?) -> URL? {
        text.flatMap { URL(string: $0) }.flatMap { ["https", "http"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
    }
}

/// Peticiones GET a Google con sus reintentos. Ningún error de aquí lleva tokens, direcciones ni contenido.
struct GoogleHTTP: Sendable {
    let tokens: any TokenProviding
    let session: URLSession
    let sleep: @Sendable (TimeInterval) async throws -> Void

    static let maxRetries = 3
    /// Una espera más larga no merece tener la lectura parada: se deja para la siguiente.
    static let maxWait: TimeInterval = 30

    func get<T: Decodable>(_ type: T.Type, host: String, path: [String], query: [(String, String)] = [], source: Source) async throws -> T {
        let url = try Self.url(host: host, path: path, query: query)
        var retries = 0
        var renewed = false
        while true {
            try Task.checkCancellation()
            let token = try await tokens.accessToken()
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue(ClientIdentity.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw GoogleError.badResponse }
            let status = http.statusCode
            if (200..<300).contains(status) {
                do { return try JSONDecoder().decode(T.self, from: data) } catch { throw GoogleError.badResponse }
            }
            if status == 401 {
                guard !renewed else { throw GoogleError.needsReconnect }
                renewed = true
                await tokens.invalidate(token)
                continue
            }
            let reasons = ErrorBody.reasons(in: data)
            let isRate = status == 429 || (status == 403 && !reasons.isDisjoint(with: ["rateLimitExceeded", "userRateLimitExceeded", "RATE_LIMIT_EXCEEDED"]))
            if isRate || (500..<600).contains(status) {
                let asked = Self.retryAfter(http)
                let wait = asked ?? TimeInterval(1 << retries)
                if retries < Self.maxRetries, wait <= Self.maxWait {
                    retries += 1
                    try await sleep(wait)
                    continue
                }
                throw isRate ? GoogleError.rateLimited(retryAfter: asked) : GoogleError.server(status: status)
            }
            if status == 403 {
                if !reasons.isDisjoint(with: ["SERVICE_DISABLED", "accessNotConfigured"]) { throw GoogleError.apiDisabled(source) }
                if !reasons.isDisjoint(with: ["ACCESS_TOKEN_SCOPE_INSUFFICIENT", "insufficientPermissions"]) { throw GoogleError.missingPermission }
                if !reasons.isDisjoint(with: ["dailyLimitExceeded", "quotaExceeded"]) { throw GoogleError.rateLimited(retryAfter: nil) }
            }
            throw GoogleError.server(status: status)
        }
    }

    /// Recorre `nextPageToken`. Si no se acaba nunca, es un fallo: dar la lista por completa sería mentir.
    func pages<P: Page>(_ type: P.Type, host: String, path: [String], query: [(String, String)], source: Source, maxPages: Int = 50) async throws -> [P.Item] {
        var items: [P.Item] = []
        var pageToken: String?
        for _ in 0..<maxPages {
            let page = try await get(P.self, host: host, path: path, query: query + (pageToken.map { [("pageToken", $0)] } ?? []), source: source)
            items += page.elements
            guard let next = page.nextPageToken, !next.isEmpty else { return items }
            pageToken = next
        }
        throw GoogleError.badResponse
    }

    static func url(host: String, path: [String], query: [(String, String)]) throws -> URL {
        // Los ids de calendario llevan «#» y «@», y el valor «+» de una hora se leería como espacio.
        var segment = CharacterSet.alphanumerics
        segment.insert(charactersIn: "-._~@")
        var value = segment
        value.insert(charactersIn: ":")
        var c = URLComponents()
        c.scheme = "https"
        c.host = host
        c.percentEncodedPath = "/" + path.map { $0.addingPercentEncoding(withAllowedCharacters: segment) ?? "" }.joined(separator: "/")
        if !query.isEmpty {
            c.percentEncodedQueryItems = query.map { URLQueryItem(name: $0.0, value: $0.1.addingPercentEncoding(withAllowedCharacters: value)) }
        }
        guard let url = c.url else { throw GoogleError.badResponse }
        return url
    }

    /// `Retry-After` puede venir en segundos o como fecha HTTP.
    static func retryAfter(_ response: HTTPURLResponse, now: () -> Date = { Date() }) -> TimeInterval? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces) else { return nil }
        if let seconds = TimeInterval(raw), seconds.isFinite { return max(0, seconds) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: raw).map { max(0, $0.timeIntervalSince(now())) }
    }
}

protocol Page: Decodable {
    associatedtype Item
    var elements: [Item] { get }
    var nextPageToken: String? { get }
}

/// Google usa dos formas de error, a veces juntas: `errors[].reason` y `details[].reason`.
private struct ErrorBody: Decodable {
    struct Entry: Decodable { var reason: String? }
    struct Payload: Decodable { var message: String?; var errors: [Entry]?; var details: [Entry]? }
    var error: Payload

    static func reasons(in data: Data) -> Set<String> {
        guard let body = try? JSONDecoder().decode(ErrorBody.self, from: data) else { return [] }
        var all = Set(((body.error.errors ?? []) + (body.error.details ?? [])).compactMap(\.reason))
        if body.error.message?.contains("insufficient authentication scopes") == true { all.insert("ACCESS_TOKEN_SCOPE_INSUFFICIENT") }
        return all
    }
}

/// Como mucho `width` peticiones a la vez, y los resultados en el orden de entrada.
func concurrentMap<T: Sendable, R: Sendable>(_ items: [T], width: Int = 5, _ transform: @escaping @Sendable (T) async throws -> R) async throws -> [R] {
    try await withThrowingTaskGroup(of: (Int, R).self) { group in
        var results = [R?](repeating: nil, count: items.count)
        var next = 0
        func add() {
            guard next < items.count else { return }
            let index = next, item = items[next]
            next += 1
            group.addTask { (index, try await transform(item)) }
        }
        for _ in 0..<width { add() }
        while let (index, value) = try await group.next() {
            results[index] = value
            add()
        }
        return results.compactMap { $0 }
    }
}
