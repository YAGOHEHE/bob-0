import Foundation
import Network

enum AtollError: Error, Equatable { case notRunning, notAllowed, disabled, refused(Int), lost }

protocol AtollLinking: AnyObject, Sendable {
    /// `asking`: pide permiso además de conectar.
    func open(asking: Bool) async throws
    func present(_ a: AtollActivity) async throws
    func update(_ a: AtollActivity) async throws
    /// Si Atoll ha confirmado que ya no está.
    @discardableResult func remove(_ id: String) async -> Bool
    func close()
}

/// JSON-RPC por WebSocket con el Atoll de este Mac. De un solo uso: cerrado o roto, no se vuelve a abrir.
/// Todo lo que cambia vive en `queue`: no depende del hilo principal ni para acabar.
final class AtollLink: AtollLinking, @unchecked Sendable {
    private static let limit = 1 << 20

    private let port: UInt16
    private let bundleID: String
    private let timeout: Double
    private let queue = DispatchQueue(label: "local.nimbus.atoll")
    private var connection: NWConnection?
    private var isReady = false
    /// Por qué ya no sirve.
    private var broken: AtollError?
    private var connecting: [CheckedContinuation<Void, Error>] = []
    private var pending: [String: (answer: CheckedContinuation<Bool, Error>, timer: DispatchWorkItem)] = [:]
    private var last = 0

    init(port: UInt16 = 9020, bundleID: String, timeout: Double = 2) {
        self.port = port
        self.bundleID = bundleID
        self.timeout = timeout
    }

    func open(asking: Bool) async throws {
        try await connect()
        guard asking else { return }
        guard try await call("atoll.requestAuthorization", [:]) else { throw AtollError.notAllowed }
    }

    func present(_ a: AtollActivity) async throws {
        _ = try await call("atoll.presentLiveActivity", ["descriptor": a.descriptor(bundleID: bundleID)])
    }

    func update(_ a: AtollActivity) async throws {
        _ = try await call("atoll.updateLiveActivity", ["descriptor": a.descriptor(bundleID: bundleID)])
    }

    @discardableResult func remove(_ id: String) async -> Bool {
        (try? await call("atoll.dismissLiveActivity", ["activityID": id])) ?? false
    }

    func close() {
        queue.async { self.fail(.lost) }
    }

    private func connect() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                if let broken = self.broken { return done.resume(throwing: broken) }
                if self.isReady { return done.resume() }
                self.connecting.append(done)
                if self.connection == nil { self.start() }
            }
        }
    }

    private func start() {
        let parameters = NWParameters.tcp
        let socket = NWProtocolWebSocket.Options()
        socket.autoReplyPing = true
        socket.maximumMessageSize = Self.limit
        parameters.defaultProtocolStack.applicationProtocols.insert(socket, at: 0)
        // Como URL: dado como máquina y puerto, el saludo de WebSocket falla (ECONNABORTED).
        let c = NWConnection(to: .url(URL(string: "ws://127.0.0.1:\(port)")!), using: parameters)
        connection = c
        c.stateUpdateHandler = { [weak self] state in
            guard let self, self.broken == nil else { return }
            switch state {
            case .ready:
                self.isReady = true
                self.receive(c)
                let waiting = self.connecting
                self.connecting = []
                waiting.forEach { $0.resume() }
            // Sin nadie escuchando se queda «esperando» en vez de fallar.
            case .waiting, .failed: self.fail(self.isReady ? .lost : .notRunning)
            default: break
            }
        }
        c.start(queue: queue)
        queue.asyncAfter(deadline: .now() + min(1, timeout)) { [weak self] in
            guard let self, !self.isReady else { return }
            self.fail(.notRunning)
        }
    }

    private func call(_ method: String, _ params: [String: Any]) async throws -> Bool {
        var params = params
        params["bundleIdentifier"] = bundleID
        return try await withCheckedThrowingContinuation { (answer: CheckedContinuation<Bool, Error>) in
            queue.async {
                guard self.broken == nil, self.isReady, let c = self.connection else { return answer.resume(throwing: self.broken ?? .lost) }
                self.last += 1
                let id = String(self.last)
                guard let data = try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "method": method, "params": params]) else {
                    return answer.resume(throwing: AtollError.lost)
                }
                let timer = DispatchWorkItem { [weak self] in self?.finish(id, .failure(AtollError.lost)) }
                self.pending[id] = (answer, timer)
                self.queue.asyncAfter(deadline: .now() + self.timeout, execute: timer)
                let context = NWConnection.ContentContext(identifier: "rpc", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
                c.send(content: data, contentContext: context, isComplete: true, completion: .contentProcessed { [weak self] error in
                    if error != nil { self?.fail(.lost) }
                })
            }
        }
    }

    /// Quien sale de `pending` se reanuda, y solo esa vez.
    private func finish(_ id: String, _ result: Result<Bool, Error>) {
        guard let p = pending.removeValue(forKey: id) else { return }
        p.timer.cancel()
        p.answer.resume(with: result)
    }

    private func receive(_ c: NWConnection) {
        c.receiveMessage { [weak self] data, context, _, error in
            guard let self, self.broken == nil else { return }
            let opcode = (context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata)?.opcode
            if error != nil { return self.fail(.lost) }
            if opcode == .ping || opcode == .pong { return self.receive(c) }
            // Cierre, fin de la conexión, demasiado grande o algo que no es JSON: se acabó.
            guard opcode == .text || opcode == .binary, let data, data.count <= Self.limit,
                  let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return self.fail(.lost) }
            self.handle(message)
            self.receive(c)
        }
    }

    private func handle(_ message: [String: Any]) {
        // Las notificaciones no traen `id`: se ignoran.
        guard let id = message["id"] as? String else { return }
        if let error = message["error"] as? [String: Any] {
            let code = error["code"] as? Int ?? 0
            finish(id, .failure(code == -32001 ? AtollError.notAllowed : code == -32002 ? .disabled : .refused(code)))
        } else {
            let result = message["result"] as? [String: Any]
            finish(id, .success(result?["authorized"] as? Bool ?? result?["success"] as? Bool ?? false))
        }
    }

    private func fail(_ error: AtollError) {
        guard broken == nil else { return }
        broken = error
        isReady = false
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        let waiting = connecting
        connecting = []
        waiting.forEach { $0.resume(throwing: error) }
        for id in Array(pending.keys) { finish(id, .failure(error)) }
    }
}
