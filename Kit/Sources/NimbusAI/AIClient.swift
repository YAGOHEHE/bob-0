import Foundation
import NimbusCore

/// Tokens de un intento. La entrada incluye lo que venga de caché, contado a precio normal.
struct Usage: Equatable { var model: String; var input = 0; var output = 0 }

/// Lo que va llegando. Se queda con lo recibido aunque la petición falle, para poder apuntar el gasto.
struct Reply {
    var blocks: [JSONValue] = []
    var stopReason: String?
    var model: String
    var usage: [Usage] = []
    /// Herramientas cuyos argumentos no eran JSON.
    var brokenTools = 0
    var receivedCharacters = 0
    var finished = false
    /// La petición ha salido y no consta que el servidor la haya rechazado: puede haberse cobrado.
    var mayBeBilled = false
    var requestBytes = 0
}

/// Un solo cliente para los dos proveedores: lo que cambia está en `AIProvider.Spec`.
public final class AIClient: Sendable {
    public let provider: AIProvider
    public let server: MiniMaxServer
    let base: URL
    private let keys: any AIKeyStoring
    let session: URLSession
    private let sleep: @Sendable (TimeInterval) async throws -> Void

    static let maxRetries = 2
    static let maxWait = 30
    private static let maxBytes = 4_000_000

    public convenience init(provider: AIProvider, keys: any AIKeyStoring, server: MiniMaxServer = .international) {
        self.init(provider: provider, keys: keys, server: server, base: provider.spec(server: server).base)
    }

    /// `base` distinta de la del proveedor solo en pruebas.
    init(provider: AIProvider, keys: any AIKeyStoring, server: MiniMaxServer = .international, base: URL,
         sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.provider = provider; self.server = server; self.keys = keys; self.base = base; self.sleep = sleep
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCredentialStorage = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 300
        session = URLSession(configuration: c, delegate: NoRedirects(), delegateQueue: nil)
    }

    deinit { session.finishTasksAndInvalidate() }

    /// Comprueba una clave. Sin argumento, la guardada. Con `model` hace además una pregunta mínima, sin ningún dato: la lista
    /// de modelos la da también una cuenta sin saldo, y decir «Funciona» con eso no era verdad.
    public func check(_ key: APIKey? = nil, model: String? = nil) async throws {
        let request = try makeRequest("v1/models", key: key)
        var unused = Reply(model: "")
        do {
            let bytes = try await open(request, &unused)
            defer { bytes.task.cancel() }
            // MiniMax puede rechazar la clave con estado 200.
            var body = Data()
            do {
                for try await byte in bytes { body.append(byte); if body.count > 200_000 { break } }
            } catch {
                if Task.isCancelled { throw CancellationError() }
                throw AIError.serviceDown
            }
            if let code = Self.baseCode(try? JSONDecoder().decode(JSONValue.self, from: body)) {
                throw Self.error(miniMax: code, retryAfter: nil) ?? .rejected(status: code)
            }
            guard let model else { return }
            try await receive(["model": .string(model), "max_tokens": .int(16), "stream": .bool(true),
                               "messages": .array([.object(["role": .string("user"), "content": .string("Hola")])])], key: key, into: &unused) { _ in }
        } catch let e as AIError {
            throw e.naming(provider, server, isPlanKey: isPlan(key))
        }
    }

    private func isPlan(_ key: APIKey?) -> Bool { provider == .minimax && (key ?? (try? keys.key(for: provider)))?.isPlanKey == true }

    func send(_ body: [String: JSONValue], into reply: inout Reply, onText: @Sendable (String) -> Void) async throws {
        do { try await receive(body, into: &reply, onText: onText) }
        catch let e as AIError { throw e.naming(provider, server, isPlanKey: isPlan(nil)) }
    }

    private func receive(_ body: [String: JSONValue], key: APIKey? = nil, into reply: inout Reply, onText: @Sendable (String) -> Void) async throws {
        var request = try makeRequest("v1/messages", key: key)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        if body["fallbacks"] != nil { request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") }
        request.httpBody = try JSONEncoder().encode(body)

        reply.requestBytes = request.httpBody?.count ?? 0
        let bytes = try await open(request, &reply)
        // Si se sale antes de tiempo, la conexión se cierra de verdad.
        defer { bytes.task.cancel() }
        do {
            // Un error puede llegar con estado 200 y en JSON, no como flujo de eventos.
            if let type = bytes.task.response?.mimeType, ["application/json", "text/html"].contains(type) {
                var body = Data()
                for try await byte in bytes { body.append(byte); if body.count > 20_000 { break } }
                let failure = Self.error(status: 200, body: body, retryAfter: nil, miniMax: provider == .minimax)
                if failure != .badResponse { reply.mayBeBilled = false }
                throw failure
            }
            var parser = StreamParser(miniMax: provider == .minimax)
            var line = Data()
            var count = 0
            var broken = false
            do {
                // Se corta por bytes y se decodifica la línea entera: un carácter partido entre dos trozos no se rompe.
                for try await byte in bytes {
                    count += 1
                    if count > Self.maxBytes { throw AIError.badResponse }
                    guard byte == UInt8(ascii: "\n") else { line.append(byte); continue }
                    try Task.checkCancellation()
                    try parser.consume(line, into: &reply, onText: onText)
                    line.removeAll(keepingCapacity: true)
                    // Con «message_stop» ya está entera: lo que venga después, o que no se cierre, da igual.
                    if reply.finished { return }
                }
            } catch let e as AIError {
                throw e
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled || error is CancellationError { throw CancellationError() }
                broken = true
            }
            // El último evento puede llegar sin salto de línea. Si está a medias, es un corte.
            do { try parser.consume(line, into: &reply, onText: onText) } catch AIError.badResponse {}
            if !broken { try Task.checkCancellation() }
            guard reply.finished else { throw AIError.cutOff }
        } catch let e as AIError {
            // Un error que dice la propia API antes de empezar no se cobra.
            if reply.usage.isEmpty, e != .cutOff, e != .badResponse { reply.mayBeBilled = false }
            throw e
        }
    }

    private func makeRequest(_ path: String, key: APIKey?) throws -> URLRequest {
        guard let key = try key ?? keys.key(for: provider) else { throw AIError.noKey }
        var request = URLRequest(url: base.appendingPathComponent(path), cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(key.value, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue(ClientIdentity.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Abre la respuesta. Solo aquí se reintenta: una vez que empieza a llegar, repetir se cobraría dos veces.
    private func open(_ request: URLRequest, _ reply: inout Reply) async throws -> URLSession.AsyncBytes {
        var retries = 0
        while true {
            try Task.checkCancellation()
            let failure: AIError
            var wait: Int?
            do {
                reply.mayBeBilled = true
                let (bytes, response) = try await session.bytes(for: request)
                guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
                if http.statusCode == 200 { return bytes }
                reply.mayBeBilled = false
                var body = Data()
                for try await byte in bytes { body.append(byte); if body.count > 20_000 { break } }
                let asked = http.value(forHTTPHeaderField: "retry-after").flatMap(Double.init).map { Int(min(max(0, $0), 86_400).rounded(.up)) }
                failure = Self.error(status: http.statusCode, body: body, retryAfter: asked, miniMax: provider == .minimax)
                switch failure {
                case .tooManyRequests, .serviceDown: wait = asked ?? (1 << retries)
                default: break
                }
            } catch let e as AIError {
                throw e
            } catch let e as URLError {
                switch e.code {
                case .cancelled: throw CancellationError()
                case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                    // La petición no ha llegado a salir: repetirla no cuesta nada.
                    reply.mayBeBilled = false
                    failure = .offline; wait = 1 << retries
                case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
                    reply.mayBeBilled = false
                    throw AIError.offline
                case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                    reply.mayBeBilled = false
                    throw AIError.serviceDown
                // Pudo salir antes de perderse: no se repite y se cuenta como gastada.
                case .networkConnectionLost: throw AIError.connectionLost
                default: throw AIError.serviceDown
                }
            }
            guard let wait, wait <= Self.maxWait, retries < Self.maxRetries else { throw failure }
            retries += 1
            try await sleep(TimeInterval(wait))
        }
    }

    static func error(status: Int, body: Data, retryAfter: Int?, miniMax: Bool = false) -> AIError {
        let json = try? JSONDecoder().decode(JSONValue.self, from: body)
        if miniMax {
            if let code = baseCode(json) ?? messageCode(json), let known = self.error(miniMax: code, retryAfter: retryAfter) { return known }
            if let code = baseCode(json), status == 200 { return .rejected(status: code) }
        }
        let error = json?["error"]
        if error?.type == "billing_error" || error?["details"]?["error_code"]?.string == "enforced_spend_limit_reached" { return .noCredit }
        // Con estado 200 solo queda el tipo que diga el cuerpo.
        if status == 200, let known = self.error(type: error?.type) { return known }
        switch status {
        case 401: return .invalidKey
        case 402: return .noCredit
        case 403: return .forbidden
        case 429: return .tooManyRequests(retryAfter: retryAfter)
        case 500...599: return .serviceDown
        case 400...499: return .rejected(status: status)
        default: return .badResponse
        }
    }

    /// El código propio de MiniMax, si no es el de éxito.
    static func baseCode(_ json: JSONValue?) -> Int? {
        json?["base_resp"]?["status_code"]?.int.flatMap { $0 == 0 ? nil : $0 }
    }

    /// En su formato compatible con Messages, el código va entre paréntesis al final del mensaje.
    static func messageCode(_ json: JSONValue?) -> Int? {
        guard let message = json?["error"]?["message"]?.string,
              let found = message.range(of: #"\(\d{4,5}\)\s*$"#, options: .regularExpression) else { return nil }
        return Int(message[found].filter(\.isNumber))
    }

    /// Los de https://platform.minimax.cn/docs/api-reference/errorcode (23-12-2026).
    static func error(miniMax code: Int, retryAfter: Int?) -> AIError? {
        switch code {
        case 1004, 2049: .invalidKey
        case 1008, 2053: .noCredit
        case 2056, 2067: .planQuota
        case 2057: .forbidden
        case 2061, 2068: .modelNotInPlan
        case 1002, 1041, 2045, 2046, 2047, 2062: .tooManyRequests(retryAfter: retryAfter)
        case 1000, 1001, 1024, 1033, 2064, 2066: .serviceDown
        case 1026, 1027: .refused
        default: nil
        }
    }

    static func error(type: String?) -> AIError? {
        switch type {
        case "overloaded_error", "api_error", "timeout_error": .serviceDown
        case "rate_limit_error": .tooManyRequests(retryAfter: nil)
        case "billing_error": .noCredit
        case "authentication_error": .invalidKey
        default: nil
        }
    }
}

/// La clave no puede acabar en otro sitio: no se sigue ninguna redirección.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
}

/// Eventos del formato Messages. Cada línea «data:» es un JSON completo.
struct StreamParser {
    private var index: [Int: Int] = [:]
    private var arguments: [Int: String] = [:]
    private let miniMax: Bool

    init(miniMax: Bool = false) { self.miniMax = miniMax }

    mutating func consume(_ line: Data, into reply: inout Reply, onText: (String) -> Void) throws {
        guard line.starts(with: Data("data:".utf8)) else { return }
        guard let event = try? JSONDecoder().decode(JSONValue.self, from: Data(line.dropFirst(5))) else { throw AIError.badResponse }
        if miniMax, let code = AIClient.baseCode(event) { throw AIClient.error(miniMax: code, retryAfter: nil) ?? .rejected(status: code) }
        let at = event["index"]?.int ?? 0
        switch event.type {
        case "message_start":
            let message = event["message"]
            if let model = message?["model"]?.string { reply.model = model }
            merge(message?["usage"], into: &reply)
        case "content_block_start":
            guard let block = event["content_block"] else { throw AIError.badResponse }
            index[at] = reply.blocks.count
            reply.blocks.append(block)
            if let text = block["text"]?.string, !text.isEmpty { reply.receivedCharacters += text.count; onText(text) }
        case "content_block_delta":
            guard let i = index[at], let delta = event["delta"] else { throw AIError.badResponse }
            switch delta.type {
            case "text_delta":
                let text = delta["text"]?.string ?? ""
                append(text, to: "text", of: &reply.blocks[i])
                reply.receivedCharacters += text.count
                onText(text)
            case "thinking_delta":
                let part = delta["thinking"]?.string ?? ""
                append(part, to: "thinking", of: &reply.blocks[i])
                // El razonamiento también se cobra: cuenta para estimar lo cortado.
                reply.receivedCharacters += part.count
            case "signature_delta": append(delta["signature"]?.string ?? "", to: "signature", of: &reply.blocks[i])
            case "input_json_delta":
                let part = delta["partial_json"]?.string ?? ""
                arguments[at, default: ""] += part
                reply.receivedCharacters += part.count
            default: break
            }
        case "content_block_stop":
            guard let i = index[at], reply.blocks[i].type == "tool_use", case .object(var block) = reply.blocks[i],
                  let json = arguments[at], !json.isEmpty else { return }
            if let input = try? JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)), case .object = input {
                block["input"] = input
            } else {
                block["input"] = .object([:])
                reply.brokenTools += 1
            }
            reply.blocks[i] = .object(block)
        case "message_delta":
            if let stop = event["delta"]?["stop_reason"]?.string { reply.stopReason = stop }
            merge(event["usage"], into: &reply)
        case "message_stop":
            reply.finished = true
        case "error":
            if miniMax, let code = AIClient.messageCode(event), let known = AIClient.error(miniMax: code, retryAfter: nil) { throw known }
            throw AIClient.error(type: event["error"]?.type) ?? AIError.badResponse
        default: break
        }
    }

    private func append(_ part: String, to key: String, of block: inout JSONValue) {
        guard case .object(var o) = block else { return }
        o[key] = .string((o[key]?.string ?? "") + part)
        block = .object(o)
    }

    // Los contadores son acumulados. Con relevo del servidor, `iterations` trae cada intento con su modelo.
    private func merge(_ usage: JSONValue?, into reply: inout Reply) {
        guard let usage else { return }
        func count(_ u: JSONValue, _ model: String) -> Usage {
            let input = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"].reduce(0) { $0 + max(0, u[$1]?.int ?? 0) }
            return Usage(model: u["model"]?.string ?? model, input: input, output: max(0, u["output_tokens"]?.int ?? 0))
        }
        if let iterations = usage["iterations"]?.array, !iterations.isEmpty {
            reply.usage = iterations.map { count($0, reply.model) }
            return
        }
        let new = count(usage, reply.model)
        guard reply.usage.count <= 1 else { return }
        let old = reply.usage.first ?? Usage(model: reply.model)
        reply.usage = [Usage(model: new.model, input: max(old.input, new.input), output: max(old.output, new.output))]
    }
}
