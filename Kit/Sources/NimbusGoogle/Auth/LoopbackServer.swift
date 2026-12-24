import Foundation
import NimbusCore
import Network

/// Escucha en 127.0.0.1, con un puerto libre, hasta recibir una sola vuelta válida de Google.
/// Todo su estado se toca únicamente desde `queue`.
final class LoopbackServer: @unchecked Sendable {
    enum Outcome: Sendable, Equatable {
        case code(String)
        /// El `error` que manda Google, ya limpio.
        case refused(String)
        case timedOut, cancelled, failed
    }

    private let queue = DispatchQueue(label: "local.nimbus.loopback")
    private let state: String
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    /// Por orden de llegada, para soltar la más antigua al llegar al tope.
    private var order: [ObjectIdentifier] = []
    private static let maxConnections = 32
    /// Lo que tiene una conexión para mandar su petición entera.
    private static let patience: TimeInterval = 5
    private var outcome: Outcome?
    private var waiter: CheckedContinuation<Outcome, Never>?
    private var starter: CheckedContinuation<UInt16, Error>?
    private var deadline: DispatchWorkItem?
    private var timeout = Duration.zero

    /// Lo que se lee si la persona dice que no.
    private let refusedText: String

    init(state: String, refusedText: String = "\(AppName.text) no puede leer nada. Puedes cerrar esta pestaña y volver a la app.") {
        self.state = state
        self.refusedText = refusedText
    }

    func start(timeout: Duration) async throws -> UInt16 {
        let params = NWParameters.tcp
        // Solo la interfaz de bucle local: nadie de la red puede llegar.
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        return try await withCheckedThrowingContinuation { c in
            queue.async {
                if self.outcome != nil { c.resume(throwing: CancellationError()); return }
                self.listener = listener
                self.starter = c
                listener.stateUpdateHandler = { [weak self] s in self?.listenerChanged(s) }
                listener.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
                self.timeout = timeout
                // Por si no llega a escuchar. El tiempo de la persona cuenta desde que se escucha.
                self.expire(after: .seconds(Self.patience))
                listener.start(queue: self.queue)
            }
        }
    }

    private func expire(after limit: Duration) {
        deadline?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.finish(.timedOut) }
        deadline = work
        queue.asyncAfter(deadline: .now() + limit / .seconds(1), execute: work)
    }

    func wait() async -> Outcome {
        await withCheckedContinuation { c in
            queue.async {
                if let outcome = self.outcome { c.resume(returning: outcome) } else { self.waiter = c }
            }
        }
    }

    func cancel() { queue.async { self.finish(.cancelled) } }

    private func listenerChanged(_ s: NWListener.State) {
        switch s {
        case .ready:
            guard let port = listener?.port?.rawValue, let starter else { return }
            expire(after: timeout)
            starter.resume(returning: port)
            self.starter = nil
        case .failed, .waiting:
            finish(.failed)
        default: break
        }
    }

    /// Deja de escuchar. La respuesta que se esté enviando termina antes de cerrar su conexión.
    private func finish(_ result: Outcome, keeping: NWConnection? = nil) {
        guard outcome == nil else { return }
        outcome = result
        deadline?.cancel(); deadline = nil
        listener?.cancel(); listener = nil
        for (id, conn) in connections where conn !== keeping { conn.cancel(); connections[id] = nil }
        starter?.resume(throwing: CancellationError()); starter = nil
        waiter?.resume(returning: result); waiter = nil
    }

    private func accept(_ conn: NWConnection) {
        guard outcome == nil else { conn.cancel(); return }
        // Las calladas no pueden dejar fuera a la vuelta de verdad: caducan, y al llegar al tope sale la más antigua.
        order.removeAll { connections[$0] == nil }
        if connections.count >= Self.maxConnections, let oldest = order.first, let old = connections[oldest] { drop(old) }
        connections[ObjectIdentifier(conn)] = conn
        order.append(ObjectIdentifier(conn))
        queue.asyncAfter(deadline: .now() + Self.patience) { [weak self, weak conn] in
            // Con resultado ya, la única que queda está recibiendo su respuesta.
            if let self, let conn, self.outcome == nil { self.drop(conn) }
        }
        conn.stateUpdateHandler = { [weak self, weak conn] s in
            guard let conn else { return }
            if case .failed = s { conn.cancel(); self?.connections[ObjectIdentifier(conn)] = nil }
        }
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func drop(_ conn: NWConnection) {
        conn.cancel()
        connections[ObjectIdentifier(conn)] = nil
    }

    /// La petición puede llegar a trozos: se junta hasta la línea en blanco.
    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self, self.connections[ObjectIdentifier(conn)] != nil else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if buffer.count > 32 * 1024 { self.drop(conn) }
            else if buffer.range(of: Data("\r\n\r\n".utf8)) != nil { self.handle(buffer, on: conn) }
            else if isComplete || error != nil { self.drop(conn) }
            else { self.receive(conn, buffer: buffer) }
        }
    }

    private func handle(_ request: Data, on conn: NWConnection) {
        let line = String(decoding: request.prefix { $0 != UInt8(ascii: "\r") }, as: UTF8.self)
        let parts = line.split(separator: " ")
        guard parts.count == 3, parts[0] == "GET", let url = URLComponents(string: String(parts[1])), url.path == "/" else {
            return respond(conn, status: "404 Not Found", title: "Aquí no hay nada", text: "Puedes cerrar esta pestaña.")
        }
        var query: [String: String] = [:]
        for item in url.queryItems ?? [] { query[item.name] = item.value }
        // Sin el `state` de este intento, la petición no cuenta y se sigue esperando.
        guard query["state"] == state else {
            return respond(conn, status: "400 Bad Request", title: "Esta vuelta no vale", text: "Vuelve a \(AppName.text) y prueba a conectar otra vez.")
        }
        let result: Outcome, title: String, text: String
        if let error = query["error"] {
            result = .refused(String(error.filter { $0.isASCII && ($0.isLetter || $0 == "_") }.prefix(60)))
            title = "No se ha dado el permiso"
            text = refusedText
        } else if let code = query["code"], !code.isEmpty {
            result = .code(code)
            title = "Permiso recibido"
            text = "Ya puedes cerrar esta pestaña y volver a \(AppName.text)."
        } else {
            return respond(conn, status: "400 Bad Request", title: "Esta vuelta no vale", text: "Vuelve a \(AppName.text) y prueba a conectar otra vez.")
        }
        respond(conn, status: "200 OK", title: title, text: text)
        finish(result, keeping: conn)
    }

    private func respond(_ conn: NWConnection, status: String, title: String, text: String) {
        let body = """
        <!doctype html><html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>\(AppName.text)</title>
        <style>:root{color-scheme:light dark}body{font:16px -apple-system,sans-serif;text-align:center;margin-top:20vh;padding:0 24px}</style></head>
        <body><h1>\(title)</h1><p>\(text)</p></body></html>
        """
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
        conn.send(content: Data((head + body).utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.drop(conn)
        })
    }
}
